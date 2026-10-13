// KinectV1Bridge
//
// Kinect for Windows SDK 1.8 -> PROTOCOL.md v1 over UDP.
//
// Seated skeleton tracking, smoothing tuned for a player who moves slowly and
// not very far, and the eleven generic joints. Skeleton and depth frames are
// read as one synchronized pair (AllFramesReady), so the depth player index
// always names a slot in the same skeleton array. From that pair the bridge
// streams the locked player's low-resolution foreground mask for Energy Slice
// and refines tracked hands against the depth image, the same way the Kinect
// v2 bridge does. Nothing else leaves this process: no colour, no audio, no
// legs.
//
// Builds against the SDK 1.8 Microsoft.Kinect.dll. Sensor streaming, seated
// mode player-index segmentation and the hand refinement still need
// verification with a connected Kinect v1 device. See bridge/README.md.

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Threading;
using KinectBridge;
using Microsoft.Kinect;

// The protocol DTO. Named like the v2 bridge so both files read the same way.
using Packet = KinectBridge.BodyFrame;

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
        private static KinectSensor _sensor;

        /// <summary>
        /// 640x480 is the full v1 depth resolution and the one hello already
        /// announces. SDK 1.x delivers the player index at this size, and the
        /// mask is reduced to at most 64x53 anyway.
        /// </summary>
        private const DepthImageFormat DepthFormat = DepthImageFormat.Resolution640x480Fps30;
        private const int DepthWidth = 640;
        private const int DepthHeight = 480;

        private static DepthImagePixel[] _rawDepth;
        private static ushort[] _depthPixels;

        /// <summary>
        /// Player index converted to the v2 body-index convention the shared
        /// mask and hand code expect: 0..5 is a skeleton array slot, 255 is
        /// nobody. SDK 1.8 reports 0 for nobody and slot + 1 for a player.
        /// </summary>
        private static byte[] _bodyIndexPixels;
        private static byte[] _smallBodyIndex;
        private static CoordinateMapper _mapper;
        private static int _minDepthMm = 800;
        private static int _maxDepthMm = 4000;
        private static int _maskWidth = BodyIndexMask.Width;
        private static int _maskHeight = BodyIndexMask.Height;
        private static readonly int[] _labelCounts = new int[6];
        private static long _frameSerial;

        /// <summary>
        /// TrackingId to a small stable bid, as in the v2 bridge. The game only
        /// checks whether bid changed, and a counter reads better in the debug
        /// overlay than the SDK's running tracking ids.
        /// </summary>
        private static readonly Dictionary<int, int> _bids = new Dictionary<int, int>();
        private static int _nextBid = 1;

        private static int Main(string[] args)
        {
            // Microsoft.Kinect.dll is not shipped with the prebuilt bridge. The
            // Kinect runtime installs it into the GAC. Without the runtime, Run
            // fails to compile on first call; report that instead of a stack trace.
            try
            {
                return Run(args);
            }
            catch (System.IO.FileNotFoundException e) when (e.FileName != null && e.FileName.StartsWith("Microsoft.Kinect", StringComparison.Ordinal))
            {
                Console.Error.WriteLine("KinectV1Bridge: Microsoft.Kinect 1.8 is not installed. Install the Kinect for Windows Runtime 1.8 or SDK 1.8.");
                return 1;
            }
        }

        [System.Runtime.CompilerServices.MethodImpl(System.Runtime.CompilerServices.MethodImplOptions.NoInlining)]
        private static int Run(string[] args)
        {
            string[] valueFlags = { "rate", "mask-size" };
            string[] boolFlags = { "near", "standing", "quiet", "multi" };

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
            bool multi = opts.Has("multi");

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

            if (!BodyIndexMask.TrySize(opts.GetString("mask-size", "64x53"),
                out _maskWidth, out _maskHeight))
            {
                Console.Error.WriteLine("KinectV1Bridge: --mask-size must be 64x53, 48x40, or 32x27.");
                return 2;
            }

            HelloInfo hello = HelloInfo.KinectV1("1.8.0");
            hello.Rate = rate;
            hello.Seated = seated;
            hello.Silhouette = true;
            hello.DepthW = DepthWidth;
            hello.DepthH = DepthHeight;

            // Near mode drops the usable minimum from about 0.8 m to about
            // 0.4 m. The calibration screen words its distance prompt from
            // min_dist, so this has to be announced honestly.
            if (near) hello.MinDist = 0.4f;

            ShutdownGuard shutdown = new ShutdownGuard();
            shutdown.Install(opts);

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

                // With skeleton tracking on, every depth pixel carries a player
                // index in its low three bits. That is the v1 equivalent of the
                // v2 BodyIndexFrame.
                sensor.DepthStream.Enable(DepthFormat);

                if (near)
                {
                    // Near mode is Kinect for Windows hardware only. An Xbox 360
                    // sensor throws InvalidOperationException here.
                    sensor.DepthStream.Range = DepthRange.Near;
                    sensor.SkeletonStream.EnableTrackingInNearRange = true;
                }

                // Reliable depth limits for the active range, in millimetres:
                // about 800..4000 by default and 400..3000 in near mode.
                _minDepthMm = sensor.DepthStream.MinDepth;
                _maxDepthMm = sensor.DepthStream.MaxDepth;

                int pixels = sensor.DepthStream.FramePixelDataLength;
                if (pixels != DepthWidth * DepthHeight)
                    throw new InvalidOperationException("Unexpected depth frame length " + pixels + ".");
                _rawDepth = new DepthImagePixel[pixels];
                _depthPixels = new ushort[pixels];
                _bodyIndexPixels = new byte[pixels];
                _smallBodyIndex = new byte[_maskWidth * _maskHeight];
                _mapper = sensor.CoordinateMapper;
                _sensor = sensor;

                // One event for the paired skeleton and depth frames. Never
                // pair the latest frames of two independent events: the player
                // index would then name slots in a different skeleton array.
                sensor.AllFramesReady += OnAllFramesReady;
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
                sender.Verbose = opts.Verbose;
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
                        "  rate=" + rate + "Hz" +
                        "  mask=" + _maskWidth + "x" + _maskHeight +
                        "  depth=" + DepthWidth + "x" + DepthHeight +
                        " " + _minDepthMm + ".." + _maxDepthMm + "mm" +
                        (multi ? "  multi=on" : ""));
                    Console.Error.WriteLine("KinectV1Bridge: Ctrl+C to stop (sends bye).");
                }

                exitCode = RunLoop(sender, shutdown, rate, seated, quiet, multi);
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

        private static void OnAllFramesReady(object sender, AllFramesReadyEventArgs e)
        {
            using (SkeletonFrame skeleton = e.OpenSkeletonFrame())
            using (DepthImageFrame depth = e.OpenDepthImageFrame())
            {
                // Either frame can already be gone under load. Skip the pair
                // rather than mix it with an older frame of the other kind.
                if (skeleton == null || depth == null) return;
                if (_rawDepth == null || depth.PixelDataLength != _rawDepth.Length) return;

                lock (_gate)
                {
                    if (_skeletons == null || _skeletons.Length != skeleton.SkeletonArrayLength)
                        _skeletons = new Skeleton[skeleton.SkeletonArrayLength];

                    // Reuse all buffers and publish only the latest pair; old
                    // sensor frames are never queued here.
                    skeleton.CopySkeletonDataTo(_skeletons);
                    depth.CopyDepthImagePixelDataTo(_rawDepth);

                    for (int i = 0; i < _rawDepth.Length; i++)
                    {
                        DepthImagePixel p = _rawDepth[i];
                        _depthPixels[i] = p.IsKnownDepth && p.Depth > 0 ? (ushort)p.Depth : (ushort)0;
                        int player = p.PlayerIndex;
                        _bodyIndexPixels[i] = player >= 1 && player <= 6 ? (byte)(player - 1) : (byte)255;
                    }

                    BodyIndexMask.Downsample(_bodyIndexPixels, DepthWidth, DepthHeight,
                        _smallBodyIndex, _labelCounts, _maskWidth, _maskHeight);
                    _frameSerial++;
                }
            }
        }

        private static void OnStatusChanged(object sender, StatusChangedEventArgs e)
        {
            // The event covers every Kinect on the machine. Only the sensor
            // this bridge streams from ends the session.
            if (e.Sensor != null && _sensor != null && e.Sensor != _sensor) return;
            if (e.Status == KinectStatus.Connected) return;

            lock (_gate) { _sensorLost = true; }
            Console.Error.WriteLine("KinectV1Bridge: sensor status changed to " + e.Status + ".");
        }

        // ------------------------------------------------------------- main loop

        private static int RunLoop(BridgeSender sender, ShutdownGuard shutdown, int rate, bool seated, bool quiet, bool multi)
        {
            MonotonicClock clock = new MonotonicClock();
            RateLimiter limiter = new RateLimiter(clock, rate);

            Packet packet = new Packet();
            BodyLock bodyLock = new BodyLock();
            List<BodyLock.Candidate> candidates = new List<BodyLock.Candidate>(6);
            byte[] maskBits = new byte[BodyIndexMask.PackedByteCount(_maskWidth, _maskHeight)];
            long lastMaskSerial = 0;

            // --multi: every fully tracked skeleton, the locked one included.
            // SDK 1.8 solves joints for at most two; PositionOnly skeletons
            // have no joints and are never sent.
            MultiBodySet everyone = multi ? new MultiBodySet() : null;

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
                int chosenSlot = -1;
                bool sendMask = false;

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

                            // Skeleton.Position is the body centre, which seated
                            // mode still solves while HipCenter is not tracked.
                            candidates.Add(new BodyLock.Candidate(BidFor(s.TrackingId), s.Position.Z));
                        }
                    }

                    bool lockChanged;
                    int lockedId = bodyLock.Update(candidates, now, out lockChanged);

                    if (lockedId >= 0 && _skeletons != null)
                    {
                        for (int i = 0; i < _skeletons.Length; i++)
                        {
                            Skeleton s = _skeletons[i];
                            if (s == null || s.TrackingState != SkeletonTrackingState.Tracked) continue;
                            if (BidFor(s.TrackingId) != lockedId) continue;
                            chosen = s;

                            // Player index is skeleton array slot plus one, so
                            // slot i is this person's mask label.
                            chosenSlot = i;
                            if (_frameSerial != lastMaskSerial)
                            {
                                BodyIndexMask.Pack(_smallBodyIndex, i, maskBits,
                                    _maskWidth, _maskHeight);
                                lastMaskSerial = _frameSerial;
                                sendMask = true;
                            }
                            break;
                        }
                    }

                    if (lockChanged && lockedId >= 0 && !quiet)
                        Console.Error.WriteLine("KinectV1Bridge: body lock moved to bid=" + lockedId + ".");

                    packet.Clear();
                    packet.Ts = clock.NextFrameMs();
                    packet.Tracked = chosen != null;
                    packet.Bid = lockedId >= 0 ? lockedId : 0;

                    // Fill runs inside the lock on purpose. CopySkeletonDataTo
                    // overwrites the Skeleton objects in place on the SDK
                    // thread, so reading chosen.Joints outside the lock could
                    // mix joints from two frames. The depth buffers the hand
                    // refinement reads belong to the same frame pair.
                    if (chosen != null) Fill(packet, chosen, chosenSlot, seated);

                    if (everyone != null)
                    {
                        // Inside the lock for the same reason as Fill above.
                        everyone.Clear();
                        if (_skeletons != null)
                        {
                            for (int i = 0; i < _skeletons.Length; i++)
                            {
                                Skeleton s = _skeletons[i];
                                if (s == null || s.TrackingState != SkeletonTrackingState.Tracked) continue;
                                if (s == chosen)
                                {
                                    everyone.AddCopy(packet);
                                    continue;
                                }
                                Packet other = everyone.Add(BidFor(s.TrackingId));
                                if (other != null) Fill(other, s, i, seated);
                            }
                        }
                    }
                }

                sender.SendBody(packet);

                // Same ts and bid as the body packet just sent, which is how
                // the game pairs a mask with its skeleton.
                if (sendMask)
                    sender.SendSilhouette(packet.Ts, packet.Bid, _maskWidth, _maskHeight, maskBits);

                // mbody packets carry the body packet's ts, which is how the
                // game groups them into one frame.
                if (everyone != null) sender.SendMultiBodies(packet.Ts, everyone);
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

        private static int BidFor(int trackingId)
        {
            int bid;
            if (_bids.TryGetValue(trackingId, out bid)) return bid;

            // A session is a few minutes and v1 tracks two skeletons at a
            // time, so this stays tiny. Clear it if it somehow does not.
            if (_bids.Count > 64) _bids.Clear();

            bid = _nextBid++;
            _bids[trackingId] = bid;
            return bid;
        }

        // ---------------------------------------------------------------- joints

        /// <summary>
        /// Maps the v1 joint enum to the eleven generic names and nothing else.
        /// ShoulderCenter, the hips, knees, ankles and feet are all tracked by
        /// the SDK and all deliberately dropped here.
        /// </summary>
        private static void Fill(Packet packet, Skeleton s, int slot, bool seated)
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

            RefineHand(packet, j, Microsoft.Kinect.JointType.HandLeft, GenericJoint.HandLeft, slot);
            RefineHand(packet, j, Microsoft.Kinect.JointType.HandRight, GenericJoint.HandRight, slot);

            if (seated) EstimateTrunkIfMissing(packet, j);
        }

        /// <summary>
        /// Replaces a tracked SDK hand joint with the centroid of this player's
        /// depth pixels around it, when that centroid is close to the joint.
        /// The search is bounded (10 px radius, 120 mm of depth, at least 8
        /// pixels, at most 8 cm of correction) and any doubt leaves the SDK
        /// joint in place. Inferred hands are never refined.
        /// </summary>
        private static void RefineHand(Packet packet, JointCollection joints,
            Microsoft.Kinect.JointType from, GenericJoint to, int slot)
        {
            if (slot < 0 || _mapper == null || _depthPixels == null) return;

            Joint hand = joints[from];
            if (hand.TrackingState != JointTrackingState.Tracked) return;

            SkeletonPoint original = hand.Position;
            if (!Finite(original)) return;
            float expectedMm = original.Z * 1000f;
            if (expectedMm < _minDepthMm || expectedMm > _maxDepthMm) return;

            DepthImagePoint seed = _mapper.MapSkeletonPointToDepthPoint(original, DepthFormat);
            float x, y;
            ushort mm;
            if (!HandDepthCentroid.TryFind(_depthPixels, _bodyIndexPixels, DepthWidth, DepthHeight,
                _minDepthMm, _maxDepthMm, slot, seed.X, seed.Y, expectedMm,
                out x, out y, out mm)) return;

            DepthImagePoint center = new DepthImagePoint();
            center.X = (int)Math.Round(x);
            center.Y = (int)Math.Round(y);
            center.Depth = mm;
            SkeletonPoint refined = _mapper.MapDepthPointToSkeletonPoint(DepthFormat, center);
            if (!Finite(refined) || refined.Z <= 0f) return;

            float dx = refined.X - original.X, dy = refined.Y - original.Y,
                dz = refined.Z - original.Z;
            if (dx * dx + dy * dy + dz * dz > 0.08f * 0.08f) return;
            packet.Set(to, refined.X, refined.Y, refined.Z, JointState.Tracked);
        }

        private static bool Finite(SkeletonPoint p)
        {
            return !(float.IsNaN(p.X) || float.IsInfinity(p.X) ||
                     float.IsNaN(p.Y) || float.IsInfinity(p.Y) ||
                     float.IsNaN(p.Z) || float.IsInfinity(p.Z));
        }

        private static void Copy(Packet packet, JointCollection joints,
            Microsoft.Kinect.JointType from, GenericJoint to)
        {
            Joint src = joints[from];
            SkeletonPoint p = src.Position;

            // JSON has no spelling for NaN or infinity. Omitting the joint is
            // the protocol's "the device did not supply it".
            if (!Finite(p)) return;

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
        private static void EstimateTrunkIfMissing(Packet packet, JointCollection joints)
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
                sensor.AllFramesReady -= OnAllFramesReady;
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
  --mask-size <size>  Player mask size: 64x53, 48x40, or 32x27.
                      default 64x53; smaller sizes use less UDP bandwidth.
  --near          Near mode: usable from about 0.4 m instead of 0.8 m.
                  Kinect for Windows hardware only, not an Xbox 360 sensor.
  --multi         Also send one mbody packet per fully tracked skeleton
                  (at most 2 on v1), after the usual body packet.
  --standing      Default tracking mode instead of seated. Seated is the
                  default because the game is designed for seated play.
  --quiet         No status lines on stderr.
  --verbose       One stats line per second on stderr.
  --parent-pid <n>  Stop cleanly once process n exits.
  --stdin-control Stop cleanly on a ""stop"" line or closed stdin.
  --help          This text.

Needs the Kinect for Windows SDK 1.8 and its runtime. With no sensor, run
bridge/SimBridge --dev kinect_v1 instead.");
        }
    }
}
