// KinectV2Bridge
//
// Kinect for Windows SDK 2.0 -> PROTOCOL.md v1 over UDP.
//
// Reads BodyFrameReader, locks onto one person, maps JointType to the eleven
// generic joints.
//
// What this bridge deliberately never touches, because Kinect v1 has no
// equivalent and the protocol forbids it:
//   HandState / HandLeftState / HandRightState   (open, closed, lasso)
//   HandTipLeft, HandTipRight, ThumbLeft, ThumbRight
//   Neck, SpineShoulder
//   Lean, LeanTrackingState
//   every leg joint
// Dwell replaces hand state everywhere in the game, so nothing is lost.
//
// UNVERIFIED. This file has never been compiled. The machine it was written on
// has no Kinect SDK 2.0 and no .NET Framework reference assemblies, so the
// Microsoft.Kinect API usage below has not been checked against the real
// thing. See bridge/README.md.

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Threading;
using KinectBridge;
using Microsoft.Kinect;

// Both namespaces define a BodyFrame, and because this file sits inside
// KinectBridge.V2 the enclosing namespace wins: an unqualified BodyFrame is
// the protocol DTO, never the SDK's frame. These two aliases make which is
// which explicit at every use.
using SdkBodyFrame = Microsoft.Kinect.BodyFrame;
using Packet = KinectBridge.BodyFrame;

namespace KinectBridge.V2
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

        private static Body[] _bodies;
        private static bool _sensorLost;
        private static bool _everAvailable;

        /// <summary>
        /// TrackingId to a small stable bid. v2 tracking ids are 64-bit and
        /// enormous; the protocol's bid is the bridge's own id and the game
        /// only checks whether it changed, so a counter is friendlier on the
        /// wire and in a debug overlay.
        /// </summary>
        private static readonly Dictionary<ulong, int> _bids = new Dictionary<ulong, int>();
        private static int _nextBid = 1;

        private static int Main(string[] args)
        {
            string[] valueFlags = { "rate" };
            string[] boolFlags = { "standing", "quiet" };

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

            // Kinect v2 has no seated tracking mode; it always solves all 25
            // joints. The hello field describes what the bridge does, not what
            // the SDK was told, and this bridge sends upper body only for a
            // seated game. --standing says so on the wire for the rare case a
            // v2 setup is used standing.
            bool seated = !opts.Has("standing");
            bool quiet = opts.Has("quiet");

            float rateF;
            if (!opts.TryGetFloat("rate", 30f, out rateF)) return 2;
            int rate = (int)Math.Round(rateF);
            if (rate < 1 || rate > 30)
            {
                // The v2 body frame source runs at 30 Hz.
                Console.Error.WriteLine("KinectV2Bridge: --rate must be 1..30, got " + rate + ".");
                return 2;
            }

            HelloInfo hello = HelloInfo.KinectV2("2.0.1410.19000");
            hello.Rate = rate;
            hello.Seated = seated;

            ShutdownGuard shutdown = new ShutdownGuard();
            shutdown.Install();

            // --- open the sensor ----------------------------------------------

            KinectSensor sensor;
            try
            {
                // Unlike v1 this never returns null and never throws when
                // nothing is plugged in. It hands back a sensor object whose
                // IsAvailable is false, so absence has to be detected by
                // waiting rather than by a null check.
                sensor = KinectSensor.GetDefault();
            }
            catch (Exception ex)
            {
                Console.Error.WriteLine("KinectV2Bridge: Kinect runtime unavailable - " + ex.Message);
                Console.Error.WriteLine("KinectV2Bridge: install Kinect for Windows SDK 2.0, or run bridge/SimBridge.");
                return 1;
            }

            if (sensor == null)
            {
                Console.Error.WriteLine("KinectV2Bridge: KinectSensor.GetDefault() returned nothing; the Kinect runtime is not installed.");
                TrySendLoneBye(opts, hello);
                return 1;
            }

            BodyFrameReader reader = null;
            try
            {
                reader = sensor.BodyFrameSource.OpenReader();
                if (reader == null) throw new InvalidOperationException("BodyFrameSource.OpenReader() returned nothing.");

                _bodies = new Body[sensor.BodyFrameSource.BodyCount];

                reader.FrameArrived += OnBodyFrameArrived;
                sensor.IsAvailableChanged += OnIsAvailableChanged;

                sensor.Open();
            }
            catch (Exception ex)
            {
                Console.Error.WriteLine("KinectV2Bridge: could not open the body frame reader - " + ex.Message);
                SafeStop(sensor, reader);
                TrySendLoneBye(opts, hello);
                return 1;
            }

            // The service takes a moment to report availability. Give it a few
            // seconds before deciding nothing is plugged in.
            if (!WaitForSensor(sensor, TimeSpan.FromSeconds(5)))
            {
                Console.Error.WriteLine("KinectV2Bridge: no Kinect v2 sensor became available within 5 s.");
                Console.Error.WriteLine("KinectV2Bridge: check the USB 3.0 connection, the power supply, and that the KinectMonitor service is running.");
                SafeStop(sensor, reader);
                TrySendLoneBye(opts, hello);
                return 1;
            }

            // --- stream --------------------------------------------------------

            BridgeSender sender;
            try
            {
                sender = new BridgeSender(opts.Host, opts.Port, hello);
            }
            catch (Exception ex)
            {
                Console.Error.WriteLine("KinectV2Bridge: cannot open UDP socket to " +
                    opts.Host + ":" + opts.Port + " - " + ex.Message);
                SafeStop(sensor, reader);
                return 1;
            }

            int exitCode;
            using (sender)
            {
                sender.StartControlListener();

                if (!quiet)
                {
                    Console.Error.WriteLine("KinectV2Bridge -> " + opts.Host + ":" + opts.Port +
                        "  mode=" + (seated ? "seated" : "standing") +
                        "  rate=" + rate + "Hz" +
                        "  bodies=" + _bodies.Length);
                    Console.Error.WriteLine("KinectV2Bridge: Ctrl+C to stop (sends bye).");
                }

                exitCode = RunLoop(sender, shutdown, rate, quiet);
            }

            SafeStop(sensor, reader);
            return exitCode;
        }

        // ---------------------------------------------------------------- events

        private static void OnBodyFrameArrived(object sender, BodyFrameArrivedEventArgs e)
        {
            using (SdkBodyFrame frame = e.FrameReference.AcquireFrame())
            {
                if (frame == null) return; // frame already dropped, normal under load

                lock (_gate)
                {
                    // GetAndRefreshBodyData reuses the Body objects in the
                    // array, so the array is allocated once and never per
                    // frame. Passing a fresh array each frame is the classic
                    // v2 allocation bug.
                    frame.GetAndRefreshBodyData(_bodies);
                }
            }
        }

        private static void OnIsAvailableChanged(object sender, IsAvailableChangedEventArgs e)
        {
            lock (_gate)
            {
                if (e.IsAvailable) { _everAvailable = true; return; }
                if (_everAvailable) _sensorLost = true;
            }

            if (!e.IsAvailable)
                Console.Error.WriteLine("KinectV2Bridge: sensor became unavailable.");
        }

        private static bool WaitForSensor(KinectSensor sensor, TimeSpan timeout)
        {
            DateTime deadline = DateTime.UtcNow + timeout;
            while (DateTime.UtcNow < deadline)
            {
                if (sensor.IsAvailable)
                {
                    lock (_gate) { _everAvailable = true; }
                    return true;
                }
                Thread.Sleep(100);
            }
            lock (_gate) { return _everAvailable; }
        }

        // ------------------------------------------------------------- main loop

        private static int RunLoop(BridgeSender sender, ShutdownGuard shutdown, int rate, bool quiet)
        {
            MonotonicClock clock = new MonotonicClock();
            RateLimiter limiter = new RateLimiter(clock, rate);

            Packet packet = new Packet();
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

                candidates.Clear();
                Body chosen = null;

                lock (_gate)
                {
                    if (_bodies != null)
                    {
                        for (int i = 0; i < _bodies.Length; i++)
                        {
                            Body b = _bodies[i];
                            if (b == null || !b.IsTracked) continue;

                            // Depth of the spine base is how close this person
                            // stands. The body lock uses it to pick the closest
                            // person, once, and then holds.
                            Joint root = b.Joints[Microsoft.Kinect.JointType.SpineBase];
                            candidates.Add(new BodyLock.Candidate(BidFor(b.TrackingId), root.Position.Z));
                        }
                    }

                    bool lockChanged;
                    int lockedId = bodyLock.Update(candidates, now, out lockChanged);

                    if (lockedId >= 0 && _bodies != null)
                    {
                        for (int i = 0; i < _bodies.Length; i++)
                        {
                            Body b = _bodies[i];
                            if (b == null || !b.IsTracked) continue;
                            if (BidFor(b.TrackingId) != lockedId) continue;
                            chosen = b;
                            break;
                        }
                    }

                    if (lockChanged && lockedId >= 0 && !quiet)
                        Console.Error.WriteLine("KinectV2Bridge: body lock moved to bid=" + lockedId + ".");

                    packet.Clear();
                    packet.Ts = clock.NowMs;
                    packet.Tracked = chosen != null;
                    packet.Bid = lockedId >= 0 ? lockedId : 0;

                    if (chosen != null) Fill(packet, chosen);
                }

                sender.SendBody(packet);
            }

            sender.SendBye();
            shutdown.SignalStopped();

            if (lost)
            {
                Console.Error.WriteLine("KinectV2Bridge: sensor disconnected, sent bye and exiting.");
                return 1;
            }

            if (!quiet)
            {
                Console.Error.WriteLine("KinectV2Bridge: sent bye. " + sender.PacketsSent +
                    " datagrams, largest " + sender.LargestDatagramBytes + " bytes.");
            }
            return 0;
        }

        private static int BidFor(ulong trackingId)
        {
            int bid;
            if (_bids.TryGetValue(trackingId, out bid)) return bid;

            // A session is a few minutes and a v2 sensor tracks six people, so
            // this dictionary stays tiny. Clear it if it somehow does not.
            if (_bids.Count > 64) _bids.Clear();

            bid = _nextBid++;
            _bids[trackingId] = bid;
            return bid;
        }

        // ---------------------------------------------------------------- joints

        /// <summary>
        /// Maps v2 JointType to the eleven generic names and nothing else.
        ///
        /// SpineMid is torso and SpineBase is hip_center, per the table in
        /// PROTOCOL.md. SpineShoulder and Neck are not read at all: v1 has no
        /// equivalent for either, so sending them would give the game a joint
        /// that exists on one generation and not the other.
        /// </summary>
        private static void Fill(Packet packet, Body b)
        {
            IReadOnlyDictionary<Microsoft.Kinect.JointType, Joint> j = b.Joints;

            Copy(packet, j, Microsoft.Kinect.JointType.Head, GenericJoint.Head);
            Copy(packet, j, Microsoft.Kinect.JointType.SpineMid, GenericJoint.Torso);
            Copy(packet, j, Microsoft.Kinect.JointType.SpineBase, GenericJoint.HipCenter);
            Copy(packet, j, Microsoft.Kinect.JointType.ShoulderLeft, GenericJoint.ShoulderLeft);
            Copy(packet, j, Microsoft.Kinect.JointType.ShoulderRight, GenericJoint.ShoulderRight);
            Copy(packet, j, Microsoft.Kinect.JointType.ElbowLeft, GenericJoint.ElbowLeft);
            Copy(packet, j, Microsoft.Kinect.JointType.ElbowRight, GenericJoint.ElbowRight);
            Copy(packet, j, Microsoft.Kinect.JointType.WristLeft, GenericJoint.WristLeft);
            Copy(packet, j, Microsoft.Kinect.JointType.WristRight, GenericJoint.WristRight);
            Copy(packet, j, Microsoft.Kinect.JointType.HandLeft, GenericJoint.HandLeft);
            Copy(packet, j, Microsoft.Kinect.JointType.HandRight, GenericJoint.HandRight);
        }

        private static void Copy(Packet packet,
            IReadOnlyDictionary<Microsoft.Kinect.JointType, Joint> joints,
            Microsoft.Kinect.JointType from, GenericJoint to)
        {
            Joint src;
            if (!joints.TryGetValue(from, out src))
            {
                // A tracked v2 body always carries all 25 joints, so this is a
                // belt-and-braces guard. Omitting the joint is correct here:
                // the device genuinely did not supply it.
                return;
            }

            CameraSpacePoint p = src.Position;

            // The v2 solver reports an unsolvable joint at negative infinity
            // rather than at the origin. Passing that through would produce
            // "-Infinity" in JSON, which no parser accepts.
            if (float.IsNaN(p.X) || float.IsInfinity(p.X) ||
                float.IsNaN(p.Y) || float.IsInfinity(p.Y) ||
                float.IsNaN(p.Z) || float.IsInfinity(p.Z))
            {
                return;
            }

            packet.Set(to, p.X, p.Y, p.Z, MapState(src.TrackingState));
        }

        private static int MapState(Microsoft.Kinect.TrackingState s)
        {
            // The three states map 1:1, which is exactly why the protocol has
            // three of them.
            switch (s)
            {
                case Microsoft.Kinect.TrackingState.Tracked: return JointState.Tracked;
                case Microsoft.Kinect.TrackingState.Inferred: return JointState.Inferred;
                default: return JointState.NotTracked;
            }
        }

        // --------------------------------------------------------------- helpers

        private static void SafeStop(KinectSensor sensor, BodyFrameReader reader)
        {
            try
            {
                if (reader != null)
                {
                    reader.FrameArrived -= OnBodyFrameArrived;
                    reader.Dispose();
                }
            }
            catch (Exception) { }

            try
            {
                if (sensor != null)
                {
                    sensor.IsAvailableChanged -= OnIsAvailableChanged;
                    sensor.Close();
                }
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
@"KinectV2Bridge - Kinect for Windows SDK 2.0 -> PROTOCOL.md v1 over UDP.

  --host <ipv4>   Game address.                default 127.0.0.1
  --port <n>      Game port.                   default 27015
  --rate <hz>     Body packet rate, 1..30.     default 30
  --standing      Announce seated=false. Kinect v2 has no seated tracking
                  mode, so this only changes what hello says about how the
                  bridge is being used.
  --quiet         No status lines on stderr.
  --help          This text.

Needs the Kinect for Windows SDK 2.0, a USB 3.0 port and the KinectMonitor
service. With no sensor, run bridge/SimBridge --dev kinect_v2 instead.");
        }
    }
}
