// SimBridge
//
// A Kinect bridge with no Kinect. It synthesises a seated skeleton and streams
// it over the real UDP protocol, so adapter selection, device compensation and
// every gesture detector can be exercised with no sensor and no SDK.
//
// It is not a mock of the protocol. It links the same BridgeCore.cs the two
// real bridges link, so anything it puts on the wire is what they put on the
// wire.

using System;
using System.Collections.Generic;
using System.Globalization;
using KinectBridge;

namespace KinectBridge.Sim
{
    internal enum Motion
    {
        /// <summary>Hand essentially still. Nothing should fire.</summary>
        Idle,

        /// <summary>Slow continuous horizontal travel for aim and rotation.</summary>
        Sweep,

        /// <summary>Move to a point, hold it, move to the next. Feeds dwell.</summary>
        Dwell,

        /// <summary>Rest, fast lateral dash, slow return. Feeds swipe.</summary>
        Swipe,

        /// <summary>Alternates tracked and untracked to exercise player_lost.</summary>
        Lost
    }

    internal static class Program
    {
        // Seated rest pose in sensor camera space, metres. Roughly a person in
        // a chair 2.1 m from the sensor, which is inside both generations'
        // usable range.
        private const float HipX = 0.00f, HipY = 0.00f, HipZ = 2.13f;
        private const float TorsoX = 0.01f, TorsoY = 0.18f, TorsoZ = 2.12f;
        private const float HeadX = 0.02f, HeadY = 0.61f, HeadZ = 2.10f;
        private const float ShoulderLX = -0.19f, ShoulderLY = 0.45f, ShoulderLZ = 2.11f;
        private const float ShoulderRX = 0.20f, ShoulderRY = 0.45f, ShoulderRZ = 2.11f;

        // Centre of the active hand's reach envelope. The hand sits here when
        // the motion generator reports zero displacement.
        private const float HandRestX = 0.30f, HandRestY = 0.00f, HandRestZ = 1.95f;

        // The resting, non-active hand.
        private const float IdleHandX = -0.30f, IdleHandY = -0.02f, IdleHandZ = 1.95f;

        /// <summary>
        /// Vertical reach as a fraction of horizontal reach. The default
        /// profile in CONTRACTS.md spans 0.70 m across and 0.55 m up-down, so
        /// vertical travel is about 0.8 of horizontal.
        /// </summary>
        private const float VerticalReachRatio = 0.8f;

        private static int Main(string[] args)
        {
            string[] valueFlags = { "dev", "motion", "noise", "reach", "rate", "hand", "duration", "players" };
            string[] boolFlags = { "intruder", "quiet", "multi" };

            BridgeOptions opts;
            if (!BridgeOptions.TryParse(args, new List<string>(valueFlags), new List<string>(boolFlags), out opts))
            {
                Console.Error.WriteLine("Try --help.");
                return 2;
            }

            if (opts.ShowHelp)
            {
                PrintUsage();
                return 0;
            }

            // --- device -----------------------------------------------------

            string dev = opts.GetString("dev", HelloInfo.DevV2);
            HelloInfo hello;
            switch (dev)
            {
                case HelloInfo.DevV1: hello = HelloInfo.KinectV1("1.8.0"); break;
                case HelloInfo.DevV2: hello = HelloInfo.KinectV2("2.0.1410.19000"); break;
                case HelloInfo.DevSim: hello = HelloInfo.Sim(); break;
                default:
                    Console.Error.WriteLine("SimBridge: --dev must be kinect_v1, kinect_v2 or sim, got '" + dev + "'.");
                    return 2;
            }

            // The sim announces the generation's real hello values but is not
            // that generation, so make the sdk string say so out loud. The game
            // only reads dev, and PROTOCOL.md requires it to tolerate anything
            // in the other fields.
            if (dev != HelloInfo.DevSim) hello.Sdk = hello.Sdk + "+sim";

            // --- motion -----------------------------------------------------

            string motionName = opts.GetString("motion", "idle");
            Motion motion;
            switch (motionName)
            {
                case "idle": motion = Motion.Idle; break;
                case "sweep": motion = Motion.Sweep; break;
                case "dwell": motion = Motion.Dwell; break;
                case "swipe": motion = Motion.Swipe; break;
                case "lost": motion = Motion.Lost; break;
                default:
                    Console.Error.WriteLine("SimBridge: --motion must be idle, sweep, dwell, swipe or lost, got '" + motionName + "'.");
                    return 2;
            }

            // --- noise ------------------------------------------------------

            // Kinect v1 skeletal data really is noisier than v2: a smaller
            // depth baseline, structured light rather than time of flight, and
            // a joint solver from 2010. The game compensates for that, so the
            // default here differs by generation and the difference is the
            // point of the flag.
            float defaultNoise = (dev == HelloInfo.DevV1) ? 0.012f : 0.004f;
            float noise;
            if (!opts.TryGetFloat("noise", defaultNoise, out noise)) return 2;
            if (noise < 0f)
            {
                Console.Error.WriteLine("SimBridge: --noise cannot be negative.");
                return 2;
            }

            // --- reach ------------------------------------------------------

            // 0.35 m matches the default AccessibilityProfile half-span. Drop
            // it to 0.10 to reproduce the player who can move a hand 10 cm and
            // confirm calibration still maps that to the full 0..1 range.
            float reach;
            if (!opts.TryGetFloat("reach", 0.35f, out reach)) return 2;
            if (reach < 0.01f)
            {
                Console.Error.WriteLine("SimBridge: --reach must be at least 0.01 m.");
                return 2;
            }

            // --- rate -------------------------------------------------------

            float rateF;
            if (!opts.TryGetFloat("rate", hello.Rate, out rateF)) return 2;
            int rate = (int)Math.Round(rateF);
            if (rate < 1 || rate > 120)
            {
                Console.Error.WriteLine("SimBridge: --rate must be 1..120, got " + rate + ".");
                return 2;
            }
            hello.Rate = rate; // hello must announce the rate body is actually sent at

            // --- hand -------------------------------------------------------

            string handName = opts.GetString("hand", "right");
            bool rightHand;
            if (handName == "right") rightHand = true;
            else if (handName == "left") rightHand = false;
            else
            {
                Console.Error.WriteLine("SimBridge: --hand must be left or right, got '" + handName + "'.");
                return 2;
            }

            bool intruder = opts.Has("intruder");
            bool quiet = opts.Has("quiet");
            bool multi = opts.Has("multi");

            // --- players ----------------------------------------------------

            // Absent means the original single-player simulation, unchanged.
            // Present, even as 1, switches to the scripted roster in
            // RunPlayersLoop, whose timings bridge/README.md documents.
            int players = 0;
            if (opts.Has("players"))
            {
                float playersF;
                if (!opts.TryGetFloat("players", 1f, out playersF)) return 2;
                players = (int)Math.Round(playersF);
                if (players < 1 || players > MultiBodySet.MaxBodies || playersF != players)
                {
                    Console.Error.WriteLine("SimBridge: --players must be a whole number 1..6, got '" +
                        opts.GetString("players", "") + "'.");
                    return 2;
                }
                if (intruder)
                {
                    Console.Error.WriteLine("SimBridge: --intruder cannot be combined with --players; the roster script already has bystanders.");
                    return 2;
                }
                if (motion == Motion.Lost)
                {
                    Console.Error.WriteLine("SimBridge: --motion lost cannot be combined with --players; the roster script controls who is visible.");
                    return 2;
                }
            }

            // hello.bodies: how many bodies mbody packets can carry. The
            // legacy simulation shows the intruder as a second body.
            hello.Bodies = players > 0 ? players : (intruder ? 2 : 1);

            // Scripted runs need a clean shutdown they can wait for. This goes
            // through the same ShutdownGuard path as Ctrl+C, so a test that
            // asserts bye arrives is testing the real shutdown, not a shortcut.
            float duration;
            if (!opts.TryGetFloat("duration", 0f, out duration)) return 2;

            // --- run --------------------------------------------------------

            ShutdownGuard shutdown = new ShutdownGuard();
            shutdown.Install(opts);

            BridgeSender sender;
            try
            {
                sender = new BridgeSender(opts.Host, opts.Port, hello);
                sender.Verbose = opts.Verbose;
            }
            catch (Exception ex)
            {
                // The sim has no sensor to lose, but the socket can still fail
                // (a bad --host, an exhausted ephemeral port range). Same
                // contract as the real bridges: clear stderr, clean exit.
                Console.Error.WriteLine("SimBridge: cannot open UDP socket to " +
                    opts.Host + ":" + opts.Port + " - " + ex.Message);
                return 1;
            }

            using (sender)
            {
                sender.ControlReceived += delegate (ControlMessage m)
                {
                    if (m.Type == "set_rate" && m.HasRate) Console.Error.WriteLine("SimBridge: game asked for rate " + m.Rate + " (honoured next tick).");
                    else if (m.Type == "set_seated" && m.HasSeated) Console.Error.WriteLine("SimBridge: game asked for seated=" + m.Seated + ".");
                };
                sender.StartControlListener();

                if (!quiet)
                {
                    Console.Error.WriteLine("SimBridge -> " + opts.Host + ":" + opts.Port +
                        "  dev=" + hello.Dev +
                        "  motion=" + motionName +
                        "  rate=" + rate + "Hz" +
                        "  reach=" + reach.ToString("0.###", CultureInfo.InvariantCulture) + "m" +
                        "  noise=" + noise.ToString("0.####", CultureInfo.InvariantCulture) + "m" +
                        "  hand=" + handName +
                        (intruder ? "  intruder=on" : "") +
                        (players > 0 ? "  players=" + players : "") +
                        (multi ? "  multi=on" : "") +
                        (duration > 0f ? "  duration=" + duration.ToString("0.##", CultureInfo.InvariantCulture) + "s" : ""));
                    Console.Error.WriteLine("SimBridge: Ctrl+C to stop (sends bye).");
                }

                if (players > 0)
                    RunPlayersLoop(sender, hello, shutdown, motion, noise, reach, rate, rightHand, quiet, duration, players, multi);
                else
                    RunLoop(sender, hello, shutdown, motion, noise, reach, rate, rightHand, intruder, quiet, duration, multi);
            }

            return 0;
        }

        private static void RunLoop(
            BridgeSender sender,
            HelloInfo hello,
            ShutdownGuard shutdown,
            Motion motion,
            float noise,
            float reach,
            int rate,
            bool rightHand,
            bool intruder,
            bool quiet,
            float duration,
            bool multi)
        {
            MonotonicClock clock = new MonotonicClock();
            RateLimiter limiter = new RateLimiter(clock, rate);
            Random rng = new Random(20260921);

            BodyFrame frame = new BodyFrame();
            BodyLock bodyLock = new BodyLock();
            List<BodyLock.Candidate> candidates = new List<BodyLock.Candidate>(2);

            // Inferred-joint run state. A real sensor loses a joint for a
            // handful of frames, not for one, so this holds the state for a
            // short run instead of flickering per frame.
            int[] inferredFramesLeft = new int[JointNames.Count];

            // v1's solver drops joints far more often than v2's.
            double inferredChance = (hello.Dev == HelloInfo.DevV1) ? 0.020 : 0.006;

            double lastHello = double.NegativeInfinity;
            int announcedBid = -1;

            // --multi only. The extra bodies draw noise from their own
            // generator so the body packet stream is the same with or
            // without --multi.
            MultiBodySet everyone = multi ? new MultiBodySet() : null;
            Random extraRng = new Random(20260930);

            while (!shutdown.StopRequested)
            {
                double now = limiter.WaitNext();
                if (shutdown.StopRequested) break;
                if (duration > 0f && now >= duration) break;

                // hello at 1 Hz, whether or not anyone is tracked.
                if (now - lastHello >= 1.0)
                {
                    sender.SendHello();
                    lastHello = now;
                }

                // --- who is visible this frame --------------------------------

                bool playerVisible = (motion != Motion.Lost) || IsTrackedWindow(now);

                candidates.Clear();
                if (playerVisible) candidates.Add(new BodyLock.Candidate(1, HipZ));

                // A passer-by walking closer to the sensor than the seated
                // player. The lock must not follow them.
                if (intruder && IsIntruderWindow(now))
                    candidates.Add(new BodyLock.Candidate(2, 1.4f));

                bool lockChanged;
                int lockedId = bodyLock.Update(candidates, now, out lockChanged);

                if (lockChanged && lockedId >= 0 && !quiet && lockedId != announcedBid)
                    Console.Error.WriteLine("SimBridge: body lock moved to bid=" + lockedId + ".");

                // --- build the packet -----------------------------------------

                frame.Clear();
                frame.Ts = clock.NextFrameMs();
                frame.Tracked = lockedId >= 0;
                frame.Bid = lockedId >= 0 ? lockedId : 0;
                if (lockedId >= 0) announcedBid = lockedId;

                if (frame.Tracked)
                {
                    float nx, ny;
                    Drive(motion, now, out nx, out ny);
                    BuildSkeleton(frame, nx, ny, reach, rightHand);
                    ApplyNoise(frame, rng, noise);
                    ApplyInferred(frame, rng, inferredChance, inferredFramesLeft);
                }

                sender.SendBody(frame);

                if (everyone != null)
                {
                    // The locked body repeats the body packet exactly. Anyone
                    // else visible gets an idle skeleton where they stand.
                    everyone.Clear();
                    for (int i = 0; i < candidates.Count; i++)
                    {
                        BodyLock.Candidate c = candidates[i];
                        if (frame.Tracked && c.Id == frame.Bid)
                        {
                            everyone.AddCopy(frame);
                            continue;
                        }
                        BodyFrame other = everyone.Add(c.Id);
                        if (other == null) continue;
                        float ox = c.Id == 1 ? 0f : IntruderX;
                        float nx, ny;
                        Drive(c.Id == 1 ? motion : Motion.Idle, now, out nx, out ny);
                        BuildSkeletonAt(other, nx, ny, reach, rightHand, false, ox, c.Depth);
                        ApplyNoise(other, extraRng, noise);
                    }
                    sender.SendMultiBodies(frame.Ts, everyone);
                }
            }

            sender.SendBye();
            shutdown.SignalStopped();

            if (!quiet)
            {
                Console.Error.WriteLine("SimBridge: sent bye. " + sender.PacketsSent +
                    " datagrams, largest " + sender.LargestDatagramBytes + " bytes (limit " +
                    BridgeSender.MaxDatagramBytes + ").");
            }
        }

        /// <summary>Where the legacy --intruder stands, beside the player.</summary>
        private const float IntruderX = -0.60f;

        // ------------------------------------------------------ roster script

        // --players N. A fixed, repeating script so a game-side roster test
        // can wait for known moments. bridge/README.md documents the same
        // numbers; change both together. Phase is seconds since the bridge
        // started, modulo ScriptCycle.
        internal const double ScriptCycle = 16.0;
        internal const double RaiseStart = 1.0, RaiseEnd = 2.5;          // every player's hand above head
        internal const double CrossStart = 3.0, CrossEnd = 6.0;          // players 0 and 1 swap places
        internal const double CrossBackStart = 11.0, CrossBackEnd = 14.0; // and swap back
        internal const double OccludeStart = 6.5, OccludeEnd = 7.5;      // player 2 hidden, returns with a new bid
        internal const double LeaveStart = 8.0, LeaveEnd = 10.5;         // player 3 gone, returns with a new bid
        private const float OccludeReturnOffset = 0.05f;
        private const double OccludeSettle = 2.0;

        private sealed class SimPlayer
        {
            public float HomeX;
            public float HomeZ;
            public int Bid;
            public bool Visible;
            public float X;
            public float Z;
            public readonly int[] InferredFramesLeft = new int[JointNames.Count];
        }

        private static void RunPlayersLoop(
            BridgeSender sender,
            HelloInfo hello,
            ShutdownGuard shutdown,
            Motion motion,
            float noise,
            float reach,
            int rate,
            bool rightHand,
            bool quiet,
            float duration,
            int count,
            bool multi)
        {
            MonotonicClock clock = new MonotonicClock();
            RateLimiter limiter = new RateLimiter(clock, rate);
            Random rng = new Random(20260921);
            double inferredChance = (hello.Dev == HelloInfo.DevV1) ? 0.020 : 0.006;

            // Spread across the floor 0.45 m apart, alternate rows 0.3 m apart
            // in depth, so the crossing pair passes one in front of the other.
            SimPlayer[] players = new SimPlayer[count];
            for (int k = 0; k < count; k++)
            {
                SimPlayer p = new SimPlayer();
                p.HomeX = (k - (count - 1) * 0.5f) * 0.45f;
                p.HomeZ = 2.1f + 0.3f * (k % 2);
                p.Bid = k + 1;
                p.Visible = true;
                p.X = p.HomeX;
                p.Z = p.HomeZ;
                players[k] = p;
            }
            int nextBid = count + 1;

            BodyFrame frame = new BodyFrame();
            BodyLock bodyLock = new BodyLock();
            List<BodyLock.Candidate> candidates = new List<BodyLock.Candidate>(count);
            MultiBodySet everyone = new MultiBodySet();

            double lastHello = double.NegativeInfinity;

            while (!shutdown.StopRequested)
            {
                double now = limiter.WaitNext();
                if (shutdown.StopRequested) break;
                if (duration > 0f && now >= duration) break;

                if (now - lastHello >= 1.0)
                {
                    sender.SendHello();
                    lastHello = now;
                }

                double phase = now % ScriptCycle;

                // --- script: who is where ------------------------------------

                candidates.Clear();
                everyone.Clear();
                for (int k = 0; k < count; k++)
                {
                    SimPlayer p = players[k];
                    bool visible = ScriptVisible(k, phase);

                    // A real sensor hands a returning person a fresh tracking
                    // id, so the bridge maps them to a fresh bid.
                    if (visible && !p.Visible)
                    {
                        p.Bid = nextBid++;
                        if (!quiet) Console.Error.WriteLine("SimBridge: player " + k + " returned as bid=" + p.Bid + ".");
                    }
                    p.Visible = visible;
                    if (!visible) continue;

                    ScriptPosition(players, k, phase, out p.X, out p.Z);
                    candidates.Add(new BodyLock.Candidate(p.Bid, p.Z));

                    float nx, ny;
                    Drive(motion, now + k * 2.3, out nx, out ny);
                    bool raise = phase >= RaiseStart && phase < RaiseEnd;

                    BodyFrame f = everyone.Add(p.Bid);
                    BuildSkeletonAt(f, nx, ny, reach, rightHand, raise, p.X, p.Z);
                    ApplyNoise(f, rng, noise);
                    ApplyInferred(f, rng, inferredChance, p.InferredFramesLeft);
                }

                bool lockChanged;
                int lockedId = bodyLock.Update(candidates, now, out lockChanged);
                if (lockChanged && lockedId >= 0 && !quiet)
                    Console.Error.WriteLine("SimBridge: body lock moved to bid=" + lockedId + ".");

                // --- body packet: the locked player, as always ---------------

                frame.Clear();
                for (int i = 0; i < everyone.Count; i++)
                {
                    if (everyone[i].Bid != lockedId) continue;
                    frame.CopyFrom(everyone[i]);
                    break;
                }
                frame.Ts = clock.NextFrameMs();
                frame.Bid = lockedId >= 0 ? lockedId : 0;
                sender.SendBody(frame);

                if (multi) sender.SendMultiBodies(frame.Ts, everyone);
            }

            sender.SendBye();
            shutdown.SignalStopped();

            if (!quiet)
            {
                Console.Error.WriteLine("SimBridge: sent bye. " + sender.PacketsSent +
                    " datagrams, largest " + sender.LargestDatagramBytes + " bytes (limit " +
                    BridgeSender.MaxDatagramBytes + ").");
            }
        }

        private static bool ScriptVisible(int k, double phase)
        {
            if (k == 2) return !(phase >= OccludeStart && phase < OccludeEnd);
            if (k == 3) return !(phase >= LeaveStart && phase < LeaveEnd);
            return true;
        }

        /// <summary>
        /// Players 0 and 1 swap places and back, keeping their bids. Player 2
        /// comes back 5 cm off its old spot and settles home over 2 s.
        /// </summary>
        private static void ScriptPosition(SimPlayer[] players, int k, double phase, out float x, out float z)
        {
            SimPlayer p = players[k];
            x = p.HomeX;
            z = p.HomeZ;

            if (k <= 1 && players.Length >= 2)
            {
                float s;
                if (phase < CrossStart) s = 0f;
                else if (phase < CrossEnd) s = SmoothStep((float)((phase - CrossStart) / (CrossEnd - CrossStart)));
                else if (phase < CrossBackStart) s = 1f;
                else if (phase < CrossBackEnd) s = 1f - SmoothStep((float)((phase - CrossBackStart) / (CrossBackEnd - CrossBackStart)));
                else s = 0f;

                float other = players[1 - k].HomeX;
                x = p.HomeX + (other - p.HomeX) * s;
                return;
            }

            if (k == 2 && phase >= OccludeEnd && phase < OccludeEnd + OccludeSettle)
                x += OccludeReturnOffset * (1f - SmoothStep((float)((phase - OccludeEnd) / OccludeSettle)));
        }

        // ------------------------------------------------------------ motion

        /// <summary>
        /// Produces normalized hand displacement in -1..+1 on each axis. The
        /// caller scales that by --reach, so every motion behaves identically
        /// for a 10 cm player and an 80 cm player.
        ///
        /// Speeds are chosen against the default AccessibilityProfile
        /// (swipe_threshold 0.18 of the calibrated span within
        /// swipe_max_duration 1.2 s). Only the swipe motion is meant to clear
        /// that; the others deliberately stay under it so each detector can be
        /// exercised on its own.
        /// </summary>
        private static void Drive(Motion motion, double t, out float nx, out float ny)
        {
            switch (motion)
            {
                case Motion.Sweep:
                    {
                        // 20 s for a full there-and-back cycle. One traverse is
                        // 10 s, so 1.2 s of it covers 0.12 of the calibrated
                        // span: aim and rotation get driven across the whole
                        // range without ever tripping a swipe.
                        nx = (float)Math.Sin(t * (2.0 * Math.PI / 20.0));
                        ny = 0.12f * (float)Math.Sin(t * (2.0 * Math.PI / 7.0));
                        return;
                    }

                case Motion.Dwell:
                    {
                        // Travel 4 s, hold 3 s. The hold is more than twice the
                        // 1.4 s default dwell_duration, and the travel is slow
                        // enough that moving between targets is not a swipe.
                        const double Travel = 4.0, Hold = 3.0;
                        double cycle = Travel + Hold;
                        int step = (int)(t / cycle);
                        double phase = t - step * cycle;

                        float fromX, fromY, toX, toY;
                        DwellPoint(step, out fromX, out fromY);
                        DwellPoint(step + 1, out toX, out toY);

                        if (phase >= Travel) { nx = toX; ny = toY; return; }

                        float k = SmoothStep((float)(phase / Travel));
                        nx = fromX + (toX - fromX) * k;
                        ny = fromY + (toY - fromY) * k;
                        return;
                    }

                case Motion.Swipe:
                    {
                        // Rest, then a 0.30 s dash across 0.45 of the calibrated
                        // span (well past the 0.18 threshold inside the 1.2 s
                        // window), then a 4 s return that is far too slow to
                        // read as a swipe back. One swipe per 5.9 s cycle,
                        // comfortably clear of the 0.6 s detector cooldown.
                        const double Rest = 1.4, Dash = 0.30, Hold = 0.2, Back = 4.0;
                        double cycle = Rest + Dash + Hold + Back;
                        int index = (int)(t / cycle);
                        double phase = t - index * cycle;

                        // Alternate direction so both swipe_left and swipe_right
                        // get exercised.
                        float peak = ((index & 1) == 0) ? 0.9f : -0.9f;

                        ny = 0f;
                        if (phase < Rest) { nx = 0f; return; }
                        phase -= Rest;
                        if (phase < Dash) { nx = peak * SmoothStep((float)(phase / Dash)); return; }
                        phase -= Dash;
                        if (phase < Hold) { nx = peak; return; }
                        phase -= Hold;
                        nx = peak * (1f - SmoothStep((float)(phase / Back)));
                        return;
                    }

                case Motion.Lost:
                case Motion.Idle:
                default:
                    {
                        // Small involuntary drift. Under the dead_zone once
                        // scaled, so nothing should fire from this alone.
                        nx = 0.05f * (float)Math.Sin(t * 0.70);
                        ny = 0.04f * (float)Math.Sin(t * 0.53 + 1.1);
                        return;
                    }
            }
        }

        private static void DwellPoint(int index, out float x, out float y)
        {
            switch (((index % 4) + 4) % 4)
            {
                case 0: x = -0.60f; y = 0.20f; return;
                case 1: x = 0.60f; y = 0.20f; return;
                case 2: x = 0.60f; y = -0.45f; return;
                default: x = -0.60f; y = -0.45f; return;
            }
        }

        private static float SmoothStep(float k)
        {
            if (k <= 0f) return 0f;
            if (k >= 1f) return 1f;
            return k * k * (3f - 2f * k);
        }

        /// <summary>4 s tracked, 3 s not. Drives player_lost and recovery.</summary>
        private static bool IsTrackedWindow(double t)
        {
            double phase = t % 7.0;
            return phase < 4.0;
        }

        /// <summary>A passer-by for 6 s out of every 15.</summary>
        private static bool IsIntruderWindow(double t)
        {
            double phase = t % 15.0;
            return phase >= 6.0 && phase < 12.0;
        }

        // ---------------------------------------------------------- skeleton

        /// <summary>
        /// BuildSkeleton, optionally with the active hand raised above the
        /// head (the join gesture), then moved so the hip stands at (x, z).
        /// The legacy single-player path calls BuildSkeleton directly so its
        /// output is unchanged.
        /// </summary>
        private static void BuildSkeletonAt(BodyFrame f, float nx, float ny, float reach, bool rightHand,
            bool raiseHand, float hipX, float hipZ)
        {
            BuildSkeleton(f, nx, ny, reach, rightHand);

            if (raiseHand)
            {
                // Straight up past the head, which is what a join gesture
                // detector looks for: hand y well above head y.
                if (rightHand)
                    PlaceArm(f, ShoulderRX, ShoulderRY, ShoulderRZ, ShoulderRX + 0.05f, HeadY + 0.25f, ShoulderRZ - 0.05f,
                        GenericJoint.ElbowRight, GenericJoint.WristRight, GenericJoint.HandRight);
                else
                    PlaceArm(f, ShoulderLX, ShoulderLY, ShoulderLZ, ShoulderLX - 0.05f, HeadY + 0.25f, ShoulderLZ - 0.05f,
                        GenericJoint.ElbowLeft, GenericJoint.WristLeft, GenericJoint.HandLeft);
            }

            float dx = hipX - HipX;
            float dz = hipZ - HipZ;
            for (int i = 0; i < f.Joints.Length; i++)
            {
                if (!f.Joints[i].Present) continue;
                f.Joints[i].X += dx;
                f.Joints[i].Z += dz;
            }
        }

        private static void BuildSkeleton(BodyFrame f, float nx, float ny, float reach, bool rightHand)
        {
            const int T = JointState.Tracked;

            f.Set(GenericJoint.HipCenter, HipX, HipY, HipZ, T);
            f.Set(GenericJoint.Torso, TorsoX, TorsoY, TorsoZ, T);
            f.Set(GenericJoint.Head, HeadX, HeadY, HeadZ, T);
            f.Set(GenericJoint.ShoulderLeft, ShoulderLX, ShoulderLY, ShoulderLZ, T);
            f.Set(GenericJoint.ShoulderRight, ShoulderRX, ShoulderRY, ShoulderRZ, T);

            float side = rightHand ? 1f : -1f;

            // Active hand, driven by the motion generator.
            float ax = side * HandRestX + nx * reach;
            float ay = HandRestY + ny * reach * VerticalReachRatio;

            // Reaching sideways carries the hand a little further from the
            // body, which keeps z from looking suspiciously constant.
            float az = HandRestZ + Math.Abs(nx) * 0.04f;

            // Resting hand.
            float rx = -side * Math.Abs(IdleHandX);
            float ry = IdleHandY;
            float rz = IdleHandZ;

            if (rightHand)
            {
                PlaceArm(f, ShoulderRX, ShoulderRY, ShoulderRZ, ax, ay, az,
                    GenericJoint.ElbowRight, GenericJoint.WristRight, GenericJoint.HandRight);
                PlaceArm(f, ShoulderLX, ShoulderLY, ShoulderLZ, rx, ry, rz,
                    GenericJoint.ElbowLeft, GenericJoint.WristLeft, GenericJoint.HandLeft);
            }
            else
            {
                PlaceArm(f, ShoulderLX, ShoulderLY, ShoulderLZ, ax, ay, az,
                    GenericJoint.ElbowLeft, GenericJoint.WristLeft, GenericJoint.HandLeft);
                PlaceArm(f, ShoulderRX, ShoulderRY, ShoulderRZ, rx, ry, rz,
                    GenericJoint.ElbowRight, GenericJoint.WristRight, GenericJoint.HandRight);
            }
        }

        /// <summary>
        /// Puts elbow and wrist on the shoulder-to-hand line, with the elbow
        /// dropped below it. Not real inverse kinematics; the game only reads
        /// hand, shoulder and torso positions, so an elbow that merely looks
        /// right in a debug overlay is enough.
        /// </summary>
        private static void PlaceArm(
            BodyFrame f,
            float sx, float sy, float sz,
            float hx, float hy, float hz,
            GenericJoint elbow, GenericJoint wrist, GenericJoint hand)
        {
            const int T = JointState.Tracked;

            float ex = sx + (hx - sx) * 0.45f;
            float ey = sy + (hy - sy) * 0.45f - 0.06f; // gravity on the elbow
            float ez = sz + (hz - sz) * 0.45f + 0.02f;

            float wx = sx + (hx - sx) * 0.90f;
            float wy = sy + (hy - sy) * 0.90f - 0.01f;
            float wz = sz + (hz - sz) * 0.90f;

            f.Set(elbow, ex, ey, ez, T);
            f.Set(wrist, wx, wy, wz, T);
            f.Set(hand, hx, hy, hz, T);
        }

        // ------------------------------------------------------------- noise

        private static void ApplyNoise(BodyFrame f, Random rng, float sigma)
        {
            if (sigma <= 0f) return;
            for (int i = 0; i < f.Joints.Length; i++)
            {
                if (!f.Joints[i].Present) continue;
                f.Joints[i].X += Gaussian(rng, sigma);
                f.Joints[i].Y += Gaussian(rng, sigma);

                // Depth is the noisiest axis on both generations.
                f.Joints[i].Z += Gaussian(rng, sigma * 1.5f);
            }
        }

        /// <summary>
        /// Box-Muller. Real sensor jitter is roughly normal, and uniform noise
        /// would give a smoothing filter an unrealistically easy time.
        /// </summary>
        private static float Gaussian(Random rng, float sigma)
        {
            double u1 = 1.0 - rng.NextDouble();
            double u2 = rng.NextDouble();
            double n = Math.Sqrt(-2.0 * Math.Log(u1)) * Math.Cos(2.0 * Math.PI * u2);
            return (float)(n * sigma);
        }

        // ---------------------------------------------------------- inferred

        /// <summary>
        /// PROTOCOL.md is explicit: a bridge marks a joint inferred rather than
        /// omitting it, so the game smooths through a brief dropout instead of
        /// calling the player lost. This never clears Present.
        /// </summary>
        private static void ApplyInferred(BodyFrame f, Random rng, double chance, int[] framesLeft)
        {
            for (int i = 0; i < f.Joints.Length; i++)
            {
                if (!f.Joints[i].Present) continue;

                if (framesLeft[i] > 0)
                {
                    framesLeft[i]--;
                    f.Joints[i].State = JointState.Inferred;
                    continue;
                }

                // Elbows, wrists and hands are the joints a real solver
                // actually loses; head and torso almost never drop out.
                bool distal = i >= (int)GenericJoint.ElbowLeft;
                double p = distal ? chance : chance * 0.25;

                if (rng.NextDouble() < p)
                {
                    framesLeft[i] = 2 + rng.Next(6); // a 3..8 frame run
                    f.Joints[i].State = JointState.Inferred;
                }
            }
        }

        // ------------------------------------------------------------- usage

        private static void PrintUsage()
        {
            Console.WriteLine(
@"SimBridge - synthetic Kinect bridge, speaks PROTOCOL.md v1 over UDP.

  --host <ipv4>     Game address.                       default 127.0.0.1
  --port <n>        Game port.                           default 27015
  --dev <name>      kinect_v1 | kinect_v2 | sim          default kinect_v2
                    Announces that generation's real hello values, so the
                    game selects the matching adapter.
  --motion <name>   idle | sweep | dwell | swipe | lost  default idle
                    idle   hand almost still, nothing should fire
                    sweep  slow full-range travel, drives aim and rotation
                    dwell  move, hold 3 s, move on; drives the dwell detector
                    swipe  rest, fast dash, slow return; alternates direction
                    lost   4 s tracked / 3 s untracked, drives player_lost
  --noise <metres>  Per-axis jitter, one sigma.
                    default 0.012 for kinect_v1, 0.004 otherwise, because v1
                    skeletal data really is noisier and the game compensates.
  --reach <metres>  Half-span the simulated hand can travel. default 0.35
                    Use 0.10 to reproduce the 10 cm reach accessibility case.
  --rate <hz>       Body packet rate, also announced in hello. default 30
  --hand <side>     left | right, which hand the motion drives. default right
  --intruder        Add a passer-by closer to the sensor than the player,
                    for 6 s out of every 15, to prove the body lock holds.
  --players <n>     Simulate n bodies (1..6) on a repeating 16 s script:
                    crossing, occlusion, leaving, and a raised hand. Each
                    body gets its own bid. See bridge/README.md for timings.
                    Omit for the original single-player simulation.
  --multi           Also send one mbody packet per visible body after each
                    body packet.
  --duration <s>    Stop after this many seconds, the same clean shutdown
                    Ctrl+C performs (bye is sent). 0 means run until Ctrl+C.
  --quiet           No status lines on stderr.
  --verbose         One stats line per second on stderr.
  --parent-pid <n>  Stop cleanly once process n exits.
  --stdin-control   Stop cleanly on a ""stop"" line or closed stdin.
  --help            This text.

Examples
  dotnet run --project bridge/SimBridge
  dotnet run --project bridge/SimBridge -- --dev kinect_v1 --motion swipe
  dotnet run --project bridge/SimBridge -- --reach 0.10 --motion dwell
  dotnet run --project bridge/SimBridge -- --multi --players 3");
        }
    }
}
