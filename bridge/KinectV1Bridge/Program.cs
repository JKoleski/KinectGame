// KinectV1Bridge
//
// Kinect for Windows SDK 1.8 -> PROTOCOL.md v1 over UDP.
//
// Seated skeleton tracking, smoothing tuned for a player who moves slowly and
// not very far, and the eleven generic joints. Nothing else leaves this
// process: no depth, no colour, no audio, no legs.
//
// UNVERIFIED. This file has never been compiled. The machine it was written on
// has no Kinect SDK 1.8 and no .NET Framework reference assemblies, so neither
// the Microsoft.Kinect API usage nor the seated-mode joint behaviour below has
// been checked against the real thing. See bridge/README.md.

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Threading;
using KinectBridge;
using Microsoft.Kinect;

namespace KinectBridge.V1
{
    internal static class Program
    {
        /// <summary>
        /// Guarded by <see cref="_gate"/>. The SDK delivers frames on its own
        /// thread; the send loop runs at the announced rate. Keeping the two
        /// apart means a stuttering sensor does not stutter the packet rate,
        /// and the game keeps seeing "bridge alive".
        /// </summary>
        private static readonly object _gate = new object();

        private static Skeleton[] _skeletons;
        private static bool _sensorLost;

        private static int Main(string[] args)
        {
            string[] valueFlags = { "rate" };
            string[] boolFlags = { "near", "standing", "quiet" };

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

            bool seated = !opts.Has("standing");
            bool near = opts.Has("near");
            bool quiet = opts.Has("quiet");

            float rateF;
            if (!opts.TryGetFloat("rate", 30f, out rateF)) return 2;
            int rate = (int)Math.Round(rateF);
            if (rate < 1 || rate > 30)
            {
                // The v1 skeleton stream runs at 30 Hz. Announcing more would
                // be a lie and the game uses rate to size its own buffers.
                Console.Error.WriteLine("KinectV1Bridge: --rate must be 1..30, got " + rate + ".");
                return 2;
            }

            HelloInfo hello = HelloInfo.KinectV1("1.8.0");
            hello.Rate = rate;
            hello.Seated = seated;

            // Near mode drops the usable minimum from about 0.8 m to about
            // 0.4 m. The calibration screen words its distance prompt from
            // min_dist, so this has to be announced honestly.
            if (near) hello.MinDist = 0.4f;

            ShutdownGuard shutdown = new ShutdownGuard();
            shutdown.Install();

            // --- find the sensor ---------------------------------------------

            KinectSensor sensor = null;
            try
            {
                sensor = KinectSensor.KinectSensors
                    .FirstOrDefault(s => s.Status == KinectStatus.Connected);
            }
            catch (Exception ex)
            {
                // A missing or half-installed Kinect runtime surfaces here as a
                // TypeInitializationException or DllNotFoundException rather
                // than a null. Exit cleanly, never with a stack trace.
                Console.Error.WriteLine("KinectV1Bridge: Kinect runtime unavailable - " + ex.Message);
                Console.Error.WriteLine("KinectV1Bridge: install Kinect for Windows SDK 1.8, or run bridge/SimBridge.");
                return 1;
            }

            if (sensor == null)
            {
                string detail = DescribeWhyNoSensor();
                Console.Error.WriteLine("KinectV1Bridge: no connected Kinect v1 sensor. " + detail);
                // Still announce the exit, so a game already listening drops to
                // its fallback adapter at once rather than waiting out the 2 s
                // timeout.
                TrySendLoneBye(opts, hello);
                return 1;
            }

            // --- configure and start -----------------------------------------

            try
            {
                sensor.SkeletonStream.TrackingMode = seated
                    ? SkeletonTrackingMode.Seated
                    : SkeletonTrackingMode.Default;

                sensor.SkeletonStream.Enable(SeatedSmoothing());

                if (near)
                {
                    // Near mode is Kinect for Windows hardware only. An Xbox 360
                    // sensor throws InvalidOperationException here.
                    sensor.DepthStream.Range = DepthRange.Near;
                    sensor.SkeletonStream.EnableTrackingInNearRange = true;
                }

                sensor.SkeletonFrameReady += OnSkeletonFrameReady;
                KinectSensor.KinectSensors.StatusChanged += OnStatusChanged;

                sensor.Start();
            }
            catch (InvalidOperationException ex)
            {
                Console.Error.WriteLine("KinectV1Bridge: sensor rejected the requested configuration - " + ex.Message);
                if (near) Console.Error.WriteLine("KinectV1Bridge: --near needs Kinect for Windows hardware; an Xbox 360 sensor cannot do it.");
                SafeStop(sensor);
                TrySendLoneBye(opts, hello);
                return 1;
            }
            catch (System.IO.IOException ex)
            {
                // Another process already owns the sensor. Common, and not a crash.
                Console.Error.WriteLine("KinectV1Bridge: sensor is already in use by another application - " + ex.Message);
                SafeStop(sensor);
                TrySendLoneBye(opts, hello);
                return 1;
            }
            catch (Exception ex)
            {
                Console.Error.WriteLine("KinectV1Bridge: could not start the sensor - " + ex.Message);
                SafeStop(sensor);
                TrySendLoneBye(opts, hello);
                return 1;
            }

            // --- stream -------------------------------------------------------

            BridgeSender sender;
            try
            {
                sender = new BridgeSender(opts.Host, opts.Port, hello);
            }
            catch (Exception ex)
            {
                Console.Error.WriteLine("KinectV1Bridge: cannot open UDP socket to " +
                    opts.Host + ":" + opts.Port + " - " + ex.Message);
                SafeStop(sensor);
                return 1;
            }

            int exitCode = 0;
            using (sender)
            {
                sender.StartControlListener();

                if (!quiet)
                {
                    Console.Error.WriteLine("KinectV1Bridge -> " + opts.Host + ":" + opts.Port +
                        "  mode=" + (seated ? "seated" : "default") +
                        (near ? " near" : "") +
                        "  rate=" + rate + "Hz");
                    Console.Error.WriteLine("KinectV1Bridge: Ctrl+C to stop (sends bye).");
                }

                exitCode = RunLoop(sender, shutdown, rate, seated, quiet);
            }

            SafeStop(sensor);
            return exitCode;
        }

        // ------------------------------------------------------------ smoothing

        /// <summary>
        /// Smoothing for a seated player who moves slowly and not very far.
        ///
        /// The SDK's own "very smooth" preset uses a 1.0 m jitter radius, which
        /// is catastrophic here: a player with a 10 cm reach makes intentional
        /// gestures of two or three centimetres, and a jitter radius larger
        /// than the gesture erases the gesture. So the temporal terms are
        /// turned up and the spatial terms are kept small.
        /// </summary>
        private static TransformSmoothParameters SeatedSmoothing()
        {
            TransformSmoothParameters p = new TransformSmoothParameters();

            // Heavy temporal averaging. v1 skeletal data is noisy and the game
            // never needs fast response; dwell and slow aim are the whole
            // interaction vocabulary.
            p.Smoothing = 0.7f;

            // Low, so the filter does not fight a slow deliberate movement and
            // drag the reported hand back toward where it was.
            p.Correction = 0.25f;

            // Deliberately low. Prediction overshoots on direction changes, and
            // an overshooting cursor slides off a dwell target and restarts the
            // 1.4 s timer just as the player finishes holding still.
            p.Prediction = 0.25f;

            // 2 cm. Below the smallest intentional gesture a 10 cm-reach player
            // can make, so real movement survives while tremor does not.
            p.JitterRadius = 0.02f;

            // 4 cm. Caps how far the filtered position may sit from the raw
            // reading, which bounds the lag the heavy smoothing introduces.
            p.MaxDeviationRadius = 0.04f;

            return p;
        }

        // --------------------------------------------------------------- events

        private static void OnSkeletonFrameReady(object sender, SkeletonFrameReadyEventArgs e)
        {
            using (SkeletonFrame frame = e.OpenSkeletonFrame())
            {
                if (frame == null) return; // frame already dropped, normal under load

                lock (_gate)
                {
                    if (_skeletons == null || _skeletons.Length != frame.SkeletonArrayLength)
                        _skeletons = new Skeleton[frame.SkeletonArrayLength];

                    frame.CopySkeletonDataTo(_skeletons);
                }
            }
        }

        private static void OnStatusChanged(object sender, StatusChangedEventArgs e)
        {
            if (e.Status == KinectStatus.Connected) return;

            lock (_gate) { _sensorLost = true; }
            Console.Error.WriteLine("KinectV1Bridge: sensor status changed to " + e.Status + ".");
        }

        // ------------------------------------------------------------- main loop

        private static int RunLoop(BridgeSender sender, ShutdownGuard shutdown, int rate, bool seated, bool quiet)
        {
            MonotonicClock clock = new MonotonicClock();
            RateLimiter limiter = new RateLimiter(clock, rate);

            BodyFrame packet = new BodyFrame();
            BodyLock bodyLock = new BodyLock();
            List<BodyLock.Candidate> candidates = new List<BodyLock.Candidate>(6);

            double lastHello = double.NegativeInfinity;
            bool lost = false;

            while (!shutdown.StopRequested)
            {
                double now = limiter.WaitNext();
                if (shutdown.StopRequested) break;

                lock (_gate)
                {
                    if (_sensorLost) lost = true;
                }
                if (lost) break;

                if (now - lastHello >= 1.0)
                {
                    sender.SendHello();
                    lastHello = now;
                }

                // Snapshot whatever the SDK thread last delivered.
                candidates.Clear();
                Skeleton chosen = null;

                lock (_gate)
                {
                    if (_skeletons != null)
                    {
                        for (int i = 0; i < _skeletons.Length; i++)
                        {
                            Skeleton s = _skeletons[i];
                            if (s == null) continue;

                            // Seated mode still reports PositionOnly skeletons
                            // for people it has found but not solved. Those have
                            // no joints, so they are not candidates.
                            if (s.TrackingState != SkeletonTrackingState.Tracked) continue;

                            candidates.Add(new BodyLock.Candidate(s.TrackingId, s.Position.Z));
                        }
                    }

                    bool lockChanged;
                    int lockedId = bodyLock.Update(candidates, now, out lockChanged);

                    if (lockedId >= 0 && _skeletons != null)
                    {
                        for (int i = 0; i < _skeletons.Length; i++)
                        {
                            Skeleton s = _skeletons[i];
                            if (s != null && s.TrackingId == lockedId) { chosen = s; break; }
                        }
                    }

                    if (lockChanged && lockedId >= 0 && !quiet)
                        Console.Error.WriteLine("KinectV1Bridge: body lock moved to bid=" + lockedId + ".");

                    packet.Clear();
                    packet.Ts = clock.NowMs;
                    packet.Tracked = chosen != null;
                    packet.Bid = chosen != null ? chosen.TrackingId : 0;

                    // Fill runs inside the lock on purpose. CopySkeletonDataTo
                    // overwrites the Skeleton objects in place on the SDK
                    // thread, so reading chosen.Joints outside the lock could
                    // mix joints from two frames.
                    if (chosen != null) Fill(packet, chosen, seated);
                }

                sender.SendBody(packet);
            }

            sender.SendBye();
            shutdown.SignalStopped();

            if (lost)
            {
                Console.Error.WriteLine("KinectV1Bridge: sensor disconnected, sent bye and exiting.");
                return 1;
            }

            if (!quiet)
            {
                Console.Error.WriteLine("KinectV1Bridge: sent bye. " + sender.PacketsSent +
                    " datagrams, largest " + sender.LargestDatagramBytes + " bytes.");
            }
            return 0;
        }

        // ---------------------------------------------------------------- joints

        /// <summary>
        /// Maps the v1 joint enum to the eleven generic names and nothing else.
        /// ShoulderCenter, the hips, knees, ankles and feet are all tracked by
        /// the SDK and all deliberately dropped here.
        /// </summary>
        private static void Fill(BodyFrame packet, Skeleton s, bool seated)
        {
            JointCollection j = s.Joints;

            Copy(packet, j, Microsoft.Kinect.JointType.Head, GenericJoint.Head);
            Copy(packet, j, Microsoft.Kinect.JointType.ShoulderLeft, GenericJoint.ShoulderLeft);
            Copy(packet, j, Microsoft.Kinect.JointType.ShoulderRight, GenericJoint.ShoulderRight);
            Copy(packet, j, Microsoft.Kinect.JointType.ElbowLeft, GenericJoint.ElbowLeft);
            Copy(packet, j, Microsoft.Kinect.JointType.ElbowRight, GenericJoint.ElbowRight);
            Copy(packet, j, Microsoft.Kinect.JointType.WristLeft, GenericJoint.WristLeft);
            Copy(packet, j, Microsoft.Kinect.JointType.WristRight, GenericJoint.WristRight);
            Copy(packet, j, Microsoft.Kinect.JointType.HandLeft, GenericJoint.HandLeft);
            Copy(packet, j, Microsoft.Kinect.JointType.HandRight, GenericJoint.HandRight);

            Copy(packet, j, Microsoft.Kinect.JointType.Spine, GenericJoint.Torso);
            Copy(packet, j, Microsoft.Kinect.JointType.HipCenter, GenericJoint.HipCenter);

            if (seated) EstimateTrunkIfMissing(packet, j);
        }

        private static void Copy(BodyFrame packet, JointCollection joints,
            Microsoft.Kinect.JointType from, GenericJoint to)
        {
            Joint src = joints[from];
            SkeletonPoint p = src.Position;
            packet.Set(to, p.X, p.Y, p.Z, MapState(src.TrackingState));
        }

        private static int MapState(JointTrackingState s)
        {
            // The three states map 1:1, which is exactly why the protocol has
            // three of them.
            switch (s)
            {
                case JointTrackingState.Tracked: return JointState.Tracked;
                case JointTrackingState.Inferred: return JointState.Inferred;
                default: return JointState.NotTracked;
            }
        }

        /// <summary>
        /// Seated mode solves ten upper-body joints and leaves Spine and
        /// HipCenter NotTracked. The game needs head, torso and one hand at
        /// state 1 or better to call the player tracked, so a bridge that
        /// passed those through untouched would report a seated player as
        /// permanently untracked.
        ///
        /// PROTOCOL.md's answer to exactly this is the inferred state: emit the
        /// joint, mark it 1, let the game smooth. So the trunk is estimated
        /// from the shoulders, which seated mode does solve, and marked
        /// inferred, because it is derived rather than measured. Scaling by
        /// shoulder width keeps the estimate sane across body sizes.
        ///
        /// A real tracked reading always wins; this only fills genuine gaps.
        /// </summary>
        private static void EstimateTrunkIfMissing(BodyFrame packet, JointCollection joints)
        {
            JointSample sl = packet.Get(GenericJoint.ShoulderLeft);
            JointSample sr = packet.Get(GenericJoint.ShoulderRight);
            if (sl.State == JointState.NotTracked || sr.State == JointState.NotTracked) return;

            float cx = (sl.X + sr.X) * 0.5f;
            float cy = (sl.Y + sr.Y) * 0.5f;
            float cz = (sl.Z + sr.Z) * 0.5f;

            float dx = sr.X - sl.X;
            float dy = sr.Y - sl.Y;
            float dz = sr.Z - sl.Z;
            float width = (float)Math.Sqrt(dx * dx + dy * dy + dz * dz);

            // Guard against a degenerate frame producing a trunk at the neck.
            if (width < 0.15f || width > 0.70f) width = 0.34f;

            if (packet.Get(GenericJoint.Torso).State == JointState.NotTracked)
                packet.Set(GenericJoint.Torso, cx, cy - 0.78f * width, cz + 0.01f, JointState.Inferred);

            if (packet.Get(GenericJoint.HipCenter).State == JointState.NotTracked)
                packet.Set(GenericJoint.HipCenter, cx, cy - 1.30f * width, cz + 0.02f, JointState.Inferred);
        }

        // --------------------------------------------------------------- helpers

        private static string DescribeWhyNoSensor()
        {
            try
            {
                if (KinectSensor.KinectSensors.Count == 0)
                    return "No sensor is plugged in.";

                List<string> states = new List<string>();
                foreach (KinectSensor s in KinectSensor.KinectSensors)
                    states.Add(s.Status.ToString());

                // NotPowered is the classic one: the USB cable is in but the
                // separate power brick is not.
                return "Found " + states.Count + " sensor(s) in state: " + string.Join(", ", states.ToArray()) + ".";
            }
            catch (Exception)
            {
                return "The Kinect runtime could not be queried.";
            }
        }

        private static void SafeStop(KinectSensor sensor)
        {
            if (sensor == null) return;
            try
            {
                sensor.SkeletonFrameReady -= OnSkeletonFrameReady;
                KinectSensor.KinectSensors.StatusChanged -= OnStatusChanged;
                if (sensor.IsRunning) sensor.Stop();
            }
            catch (Exception) { }
        }

        /// <summary>
        /// Announces a shutdown we never really started. The game drops to its
        /// fallback adapter immediately instead of waiting out the 2 s timeout.
        /// </summary>
        private static void TrySendLoneBye(BridgeOptions opts, HelloInfo hello)
        {
            try
            {
                using (BridgeSender s = new BridgeSender(opts.Host, opts.Port, hello))
                {
                    s.SendBye();
                    Thread.Sleep(20); // let the datagram leave before the socket closes
                }
            }
            catch (Exception) { }
        }

        private static void PrintUsage()
        {
            Console.WriteLine(
@"KinectV1Bridge - Kinect for Windows SDK 1.8 -> PROTOCOL.md v1 over UDP.

  --host <ipv4>   Game address.                default 127.0.0.1
  --port <n>      Game port.                   default 27015
  --rate <hz>     Body packet rate, 1..30.     default 30
  --near          Near mode: usable from about 0.4 m instead of 0.8 m.
                  Kinect for Windows hardware only, not an Xbox 360 sensor.
  --standing      Default tracking mode instead of seated. Seated is the
                  default because the game is designed for seated play.
  --quiet         No status lines on stderr.
  --help          This text.

Needs the Kinect for Windows SDK 1.8 and its runtime. With no sensor, run
bridge/SimBridge --dev kinect_v1 instead.");
        }
    }
}
