// BridgeCore.cs
//
// The single shared source file for every Kinect bridge. SimBridge,
// KinectV1Bridge and KinectV2Bridge all <Compile Include> this exact file, so
// the wire format physically cannot drift between them.
//
// Everything here implements docs/PROTOCOL.md v1. Read that first.
//
// Two constraints shape this file:
//   * It compiles under net7.0 AND net48, so it stays inside C# 7.3 and uses
//     nothing outside the BCL. All three projects pin LangVersion 7.3, which
//     means a net7.0-only language feature fails the SimBridge build here
//     instead of silently breaking the two bridges nobody can compile.
//   * JSON is hand-written. System.Text.Json is not in net48 without a package,
//     and hand-writing also pins number formatting to the invariant culture. On
//     a machine with a comma decimal separator the alternative emits "0,32" and
//     produces invalid JSON.

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading;

namespace KinectBridge
{
    // ---------------------------------------------------------------- joints

    /// <summary>
    /// The eleven generic joints from PROTOCOL.md, in the order the protocol
    /// lists them. This enum is the only joint vocabulary any bridge may use.
    /// Adding a member is a protocol change.
    /// </summary>
    public enum GenericJoint
    {
        Head = 0,
        Torso = 1,
        HipCenter = 2,
        ShoulderLeft = 3,
        ShoulderRight = 4,
        ElbowLeft = 5,
        ElbowRight = 6,
        WristLeft = 7,
        WristRight = 8,
        HandLeft = 9,
        HandRight = 10
    }

    public static class JointNames
    {
        public const int Count = 11;

        /// <summary>Wire names, indexed by GenericJoint.</summary>
        public static readonly string[] All =
        {
            "head",
            "torso",
            "hip_center",
            "shoulder_left",
            "shoulder_right",
            "elbow_left",
            "elbow_right",
            "wrist_left",
            "wrist_right",
            "hand_left",
            "hand_right"
        };

        public static string Of(GenericJoint j)
        {
            return All[(int)j];
        }
    }

    /// <summary>Joint tracking state. Both SDKs expose exactly these three.</summary>
    public static class JointState
    {
        public const int NotTracked = 0;
        public const int Inferred = 1;
        public const int Tracked = 2;
    }

    /// <summary>
    /// One joint in sensor camera space: metres, +X to the sensor's
    /// left-as-viewed, +Y up, +Z away from the sensor. Both SDKs already use
    /// this convention, so no bridge transforms coordinates.
    /// </summary>
    public struct JointSample
    {
        public float X;
        public float Y;
        public float Z;
        public int State;

        /// <summary>
        /// False means this device cannot supply the joint. It is then omitted
        /// from the packet rather than sent as null.
        /// </summary>
        public bool Present;

        public static JointSample Make(float x, float y, float z, int state)
        {
            JointSample s;
            s.X = x; s.Y = y; s.Z = z; s.State = state; s.Present = true;
            return s;
        }

        public static JointSample Absent()
        {
            JointSample s;
            s.X = 0f; s.Y = 0f; s.Z = 0f; s.State = JointState.NotTracked; s.Present = false;
            return s;
        }
    }

    /// <summary>One body packet's worth of state.</summary>
    public sealed class BodyFrame
    {
        public long Ts;
        public bool Tracked;
        public int Bid;
        public readonly JointSample[] Joints = new JointSample[JointNames.Count];

        public void Clear()
        {
            Tracked = false;
            Bid = 0;
            for (int i = 0; i < Joints.Length; i++) Joints[i] = JointSample.Absent();
        }

        public void Set(GenericJoint j, float x, float y, float z, int state)
        {
            Joints[(int)j] = JointSample.Make(x, y, z, state);
        }

        public JointSample Get(GenericJoint j)
        {
            return Joints[(int)j];
        }
    }

    // ----------------------------------------------------------------- hello

    /// <summary>
    /// Contents of the hello packet. The game picks its adapter from Dev and
    /// never probes for an SDK itself, so these values are the whole
    /// device-detection mechanism.
    /// </summary>
    public sealed class HelloInfo
    {
        public string Dev = "sim";
        public string Sdk = "0.0.0";
        public int Rate = 30;
        public float FovH;
        public float FovV;
        public int DepthW;
        public int DepthH;
        public float MinDist;
        public float MaxDist;
        public bool Seated = true;

        public const string DevV1 = "kinect_v1";
        public const string DevV2 = "kinect_v2";
        public const string DevSim = "sim";

        /// <summary>
        /// Kinect for Windows v1: 57 x 43 degrees, 640x480 depth, usable from
        /// about 0.8 m in default range (about 0.4 m in near mode).
        /// </summary>
        public static HelloInfo KinectV1(string sdkVersion)
        {
            HelloInfo h = new HelloInfo();
            h.Dev = DevV1;
            h.Sdk = sdkVersion;
            h.Rate = 30;
            h.FovH = 57.0f; h.FovV = 43.0f;
            h.DepthW = 640; h.DepthH = 480;
            h.MinDist = 0.8f; h.MaxDist = 4.0f;
            h.Seated = true;
            return h;
        }

        /// <summary>
        /// Kinect for Windows v2: 70.6 x 60 degrees, 512x424 depth, usable from
        /// about 0.5 m.
        /// </summary>
        public static HelloInfo KinectV2(string sdkVersion)
        {
            HelloInfo h = new HelloInfo();
            h.Dev = DevV2;
            h.Sdk = sdkVersion;
            h.Rate = 30;
            h.FovH = 70.6f; h.FovV = 60.0f;
            h.DepthW = 512; h.DepthH = 424;
            h.MinDist = 0.5f; h.MaxDist = 4.5f;
            h.Seated = true;
            return h;
        }

        /// <summary>
        /// A bridge that announces itself honestly as synthetic. SimBridge can
        /// also impersonate either real generation; see its --dev flag.
        /// </summary>
        public static HelloInfo Sim()
        {
            HelloInfo h = KinectV2("sim");
            h.Dev = DevSim;
            return h;
        }
    }

    // ------------------------------------------------------------------ json

    /// <summary>
    /// A deliberately tiny JSON writer and scraper. The protocol has three
    /// outbound packet shapes and three inbound ones, all flat, so a full
    /// parser would be more code than the thing it parses.
    /// </summary>
    public static class Json
    {
        private static readonly CultureInfo Inv = CultureInfo.InvariantCulture;

        /// <summary>
        /// Four decimals is 0.1 mm of resolution, far finer than either sensor
        /// resolves, and it keeps the body packet near 400 bytes.
        /// </summary>
        public static string Num(float v)
        {
            if (float.IsNaN(v) || float.IsInfinity(v)) return "0";
            return v.ToString("0.####", Inv);
        }

        public static void AppendString(StringBuilder sb, string s)
        {
            sb.Append('"');
            for (int i = 0; i < s.Length; i++)
            {
                char c = s[i];
                switch (c)
                {
                    case '"': sb.Append("\\\""); break;
                    case '\\': sb.Append("\\\\"); break;
                    case '\n': sb.Append("\\n"); break;
                    case '\r': sb.Append("\\r"); break;
                    case '\t': sb.Append("\\t"); break;
                    default:
                        if (c < 0x20) sb.Append("\\u").Append(((int)c).ToString("x4", Inv));
                        else sb.Append(c);
                        break;
                }
            }
            sb.Append('"');
        }

        public static string Hello(HelloInfo h)
        {
            StringBuilder sb = new StringBuilder(256);
            sb.Append("{\"t\":\"hello\",\"proto\":1,\"dev\":");
            AppendString(sb, h.Dev);
            sb.Append(",\"sdk\":");
            AppendString(sb, h.Sdk);
            sb.Append(",\"rate\":").Append(h.Rate.ToString(Inv));
            sb.Append(",\"fov\":[").Append(Num(h.FovH)).Append(',').Append(Num(h.FovV)).Append(']');
            sb.Append(",\"depth\":[").Append(h.DepthW.ToString(Inv)).Append(',').Append(h.DepthH.ToString(Inv)).Append(']');
            sb.Append(",\"min_dist\":").Append(Num(h.MinDist));
            sb.Append(",\"max_dist\":").Append(Num(h.MaxDist));
            sb.Append(",\"seated\":").Append(h.Seated ? "true" : "false");
            sb.Append('}');
            return sb.ToString();
        }

        public static string Body(BodyFrame f)
        {
            StringBuilder sb = new StringBuilder(640);
            sb.Append("{\"t\":\"body\",\"ts\":").Append(f.Ts.ToString(Inv));
            sb.Append(",\"tracked\":").Append(f.Tracked ? "true" : "false");
            sb.Append(",\"bid\":").Append(f.Bid.ToString(Inv));

            // When tracked is false, j is omitted entirely.
            if (f.Tracked)
            {
                sb.Append(",\"j\":{");
                bool first = true;
                for (int i = 0; i < JointNames.Count; i++)
                {
                    JointSample s = f.Joints[i];
                    if (!s.Present) continue; // never emitted as null
                    if (!first) sb.Append(',');
                    first = false;
                    AppendString(sb, JointNames.All[i]);
                    sb.Append(":[")
                      .Append(Num(s.X)).Append(',')
                      .Append(Num(s.Y)).Append(',')
                      .Append(Num(s.Z)).Append(',')
                      .Append(s.State.ToString(Inv))
                      .Append(']');
                }
                sb.Append('}');
            }
            sb.Append('}');
            return sb.ToString();
        }

        public static string Bye(string dev)
        {
            StringBuilder sb = new StringBuilder(48);
            sb.Append("{\"t\":\"bye\",\"dev\":");
            AppendString(sb, dev);
            sb.Append('}');
            return sb.ToString();
        }

        public static string Pong()
        {
            return "{\"t\":\"pong\"}";
        }

        // --- scraping, for the optional game-to-bridge control packets -------

        private static int FindValue(string json, string key)
        {
            string needle = "\"" + key + "\"";
            int k = json.IndexOf(needle, StringComparison.Ordinal);
            if (k < 0) return -1;
            int i = k + needle.Length;
            while (i < json.Length && (json[i] == ' ' || json[i] == '\t')) i++;
            if (i >= json.Length || json[i] != ':') return -1;
            i++;
            while (i < json.Length && (json[i] == ' ' || json[i] == '\t')) i++;
            return i < json.Length ? i : -1;
        }

        public static bool TryGetString(string json, string key, out string value)
        {
            value = null;
            int i = FindValue(json, key);
            if (i < 0 || json[i] != '"') return false;
            i++;
            StringBuilder sb = new StringBuilder();
            while (i < json.Length && json[i] != '"')
            {
                if (json[i] == '\\' && i + 1 < json.Length) i++;
                sb.Append(json[i]);
                i++;
            }
            value = sb.ToString();
            return true;
        }

        public static bool TryGetInt(string json, string key, out int value)
        {
            value = 0;
            int i = FindValue(json, key);
            if (i < 0) return false;
            int start = i;
            while (i < json.Length && (char.IsDigit(json[i]) || json[i] == '-' || json[i] == '+')) i++;
            if (i <= start) return false;
            return int.TryParse(json.Substring(start, i - start), NumberStyles.Integer, Inv, out value);
        }

        public static bool TryGetBool(string json, string key, out bool value)
        {
            value = false;
            int i = FindValue(json, key);
            if (i < 0) return false;
            if (string.CompareOrdinal(json, i, "true", 0, 4) == 0) { value = true; return true; }
            if (string.CompareOrdinal(json, i, "false", 0, 5) == 0) { value = false; return true; }
            return false;
        }
    }

    // ----------------------------------------------------------------- clock

    /// <summary>
    /// Millisecond timestamps for the ts field. The protocol asks only for
    /// monotonicity with an unspecified origin, and a Stopwatch gives that
    /// without the wall clock stepping backwards over an NTP correction or a
    /// DST change mid-session.
    /// </summary>
    public sealed class MonotonicClock
    {
        private readonly System.Diagnostics.Stopwatch _sw = System.Diagnostics.Stopwatch.StartNew();
        private readonly long _origin = DateTime.UtcNow.Ticks / TimeSpan.TicksPerMillisecond;

        public long NowMs { get { return _origin + _sw.ElapsedMilliseconds; } }
        public double NowSeconds { get { return _sw.Elapsed.TotalSeconds; } }
    }

    // ------------------------------------------------------------- body lock

    /// <summary>
    /// Which visible person the bridge follows.
    ///
    /// A player with limited movement must not lose control to someone walking
    /// behind them, so once a body is locked the bridge stays on it for as long
    /// as the sensor still tracks it, however close a newcomer gets. Only when
    /// the locked body has been gone for ReleaseAfterSeconds does the bridge
    /// re-acquire, and a re-acquire onto a different id is reported so the
    /// caller can announce it through the packet's bid field.
    /// </summary>
    public sealed class BodyLock
    {
        /// <summary>
        /// How long a vanished body keeps its lock. Long enough to ride out an
        /// occlusion (an arm crossing the torso, a brief turn), short enough
        /// that a player who actually leaves frees the sensor.
        /// </summary>
        public double ReleaseAfterSeconds = 1.5;

        /// <summary>
        /// At re-acquire time a candidate must beat the remembered distance by
        /// this margin to be preferred, so two people standing at the same
        /// depth do not swap the lock back and forth every frame.
        /// </summary>
        public float ReacquireMarginMetres = 0.25f;

        private int _lockedId = -1;
        private int _lastLockedId = -1;
        private float _lockedDepth;
        private double _lastSeenSeconds = double.NegativeInfinity;
        private bool _everLocked;

        public int LockedId { get { return _lockedId; } }
        public bool HasLock { get { return _lockedId >= 0; } }

        /// <summary>A tracked person the sensor can currently see.</summary>
        public struct Candidate
        {
            public int Id;

            /// <summary>
            /// Distance from the sensor in metres, normally the z of the spine
            /// or hip centre.
            /// </summary>
            public float Depth;

            public Candidate(int id, float depth) { Id = id; Depth = depth; }
        }

        /// <summary>
        /// Feed every currently tracked body. Returns the id to follow, or -1
        /// when nobody should be followed this frame. lockChanged is true only
        /// on the frame the followed person genuinely changes.
        /// </summary>
        public int Update(IList<Candidate> candidates, double nowSeconds, out bool lockChanged)
        {
            lockChanged = false;

            // Is the locked body still visible? If so, nothing else matters.
            if (_lockedId >= 0)
            {
                for (int i = 0; i < candidates.Count; i++)
                {
                    if (candidates[i].Id != _lockedId) continue;
                    _lockedDepth = candidates[i].Depth;
                    _lastSeenSeconds = nowSeconds;
                    return _lockedId;
                }

                // Gone, but hold the lock through the grace window.
                if (nowSeconds - _lastSeenSeconds < ReleaseAfterSeconds) return -1;

                _lockedId = -1;
            }

            if (candidates.Count == 0) return -1;

            // Re-acquire: closest to the sensor wins.
            Candidate best = candidates[0];
            for (int i = 1; i < candidates.Count; i++)
                if (candidates[i].Depth < best.Depth) best = candidates[i];

            // If the last player's depth is remembered, only let a newcomer
            // take over when they are clearly closer than that.
            if (_everLocked && best.Depth >= _lockedDepth - ReacquireMarginMetres)
            {
                for (int i = 0; i < candidates.Count; i++)
                {
                    if (candidates[i].Id != _lastLockedId) continue;
                    best = candidates[i];
                    break;
                }
            }

            lockChanged = !_everLocked || _lastLockedId != best.Id;
            _lockedId = best.Id;
            _lastLockedId = best.Id;
            _lockedDepth = best.Depth;
            _lastSeenSeconds = nowSeconds;
            _everLocked = true;
            return _lockedId;
        }

        public void Reset()
        {
            _lockedId = -1;
            _lastLockedId = -1;
            _everLocked = false;
            _lastSeenSeconds = double.NegativeInfinity;
        }
    }

    // ---------------------------------------------------------------- sender

    /// <summary>A control packet the game sent back to the bridge.</summary>
    public sealed class ControlMessage
    {
        public string Type;
        public int Rate;
        public bool HasRate;
        public bool Seated;
        public bool HasSeated;
    }

    /// <summary>
    /// The UDP side of every bridge: sends hello/body/bye, enforces the
    /// datagram size limit, and answers the optional control packets.
    /// </summary>
    public sealed class BridgeSender : IDisposable
    {
        /// <summary>PROTOCOL.md: datagrams must stay under 1200 bytes.</summary>
        public const int MaxDatagramBytes = 1200;

        private readonly UdpClient _client;
        private readonly HelloInfo _hello;
        private readonly string _helloJson;
        private readonly object _sendLock = new object();
        private Thread _rxThread;
        private volatile bool _running;
        private bool _byeSent;
        private bool _oversizeWarned;

        public string Host { get; private set; }
        public int Port { get; private set; }
        public long PacketsSent { get; private set; }
        public int LargestDatagramBytes { get; private set; }

        /// <summary>Raised on the receive thread for ping / set_rate / set_seated.</summary>
        public event Action<ControlMessage> ControlReceived;

        public BridgeSender(string host, int port, HelloInfo hello)
        {
            Host = host;
            Port = port;
            _hello = hello;
            _helloJson = Json.Hello(hello);

            _client = new UdpClient(AddressFamily.InterNetwork);

            // Connecting fixes the destination and filters inbound datagrams to
            // the game's endpoint, which is exactly the "the game can optionally
            // reply to the bridge's source address" path in the protocol.
            _client.Connect(IPAddress.Parse(host), port);
        }

        public void StartControlListener()
        {
            if (_rxThread != null) return;
            _running = true;
            _rxThread = new Thread(ReceiveLoop);
            _rxThread.IsBackground = true;
            _rxThread.Name = "bridge-control-rx";
            _rxThread.Start();
        }

        private void ReceiveLoop()
        {
            IPEndPoint any = new IPEndPoint(IPAddress.Any, 0);
            while (_running)
            {
                try
                {
                    byte[] data = _client.Receive(ref any);
                    string json = Encoding.UTF8.GetString(data);
                    string type;
                    if (!Json.TryGetString(json, "t", out type)) continue;

                    if (type == "ping")
                    {
                        SendRaw(Json.Pong());
                        continue;
                    }

                    ControlMessage msg = new ControlMessage();
                    msg.Type = type;
                    int rate;
                    if (Json.TryGetInt(json, "rate", out rate)) { msg.Rate = rate; msg.HasRate = true; }
                    bool seated;
                    if (Json.TryGetBool(json, "seated", out seated)) { msg.Seated = seated; msg.HasSeated = true; }

                    Action<ControlMessage> handler = ControlReceived;
                    if (handler != null) handler(msg);
                }
                catch (SocketException)
                {
                    // A connected UDP socket surfaces ICMP port-unreachable as a
                    // SocketException while the game is not listening yet.
                    // Fire-and-forget means that is normal, so keep going.
                }
                catch (ObjectDisposedException) { return; }
                catch (Exception) { return; }
            }
        }

        private void SendRaw(string json)
        {
            byte[] bytes = Encoding.UTF8.GetBytes(json);
            if (bytes.Length > LargestDatagramBytes) LargestDatagramBytes = bytes.Length;

            if (bytes.Length >= MaxDatagramBytes)
            {
                // The schema is fixed at eleven joints, so this is unreachable
                // short of a protocol change. Say so loudly once rather than
                // quietly emit something the game may not reassemble.
                if (!_oversizeWarned)
                {
                    _oversizeWarned = true;
                    Console.Error.WriteLine("bridge: datagram of " + bytes.Length +
                        " bytes exceeds the " + MaxDatagramBytes + " byte protocol limit; dropping.");
                }
                return;
            }

            lock (_sendLock)
            {
                try
                {
                    _client.Send(bytes, bytes.Length);
                    PacketsSent++;
                }
                catch (SocketException)
                {
                    // Nothing bound on the far side yet. Fire-and-forget.
                }
                catch (ObjectDisposedException) { }
            }
        }

        public void SendHello() { SendRaw(_helloJson); }

        public void SendBody(BodyFrame frame) { SendRaw(Json.Body(frame)); }

        /// <summary>Idempotent, because Ctrl+C and process exit both call it.</summary>
        public void SendBye()
        {
            lock (_sendLock)
            {
                if (_byeSent) return;
                _byeSent = true;
            }
            SendRaw(Json.Bye(_hello.Dev));
        }

        public void Dispose()
        {
            _running = false;
            try { _client.Close(); } catch (Exception) { }
        }
    }

    // --------------------------------------------------------------- options

    /// <summary>
    /// Command-line parsing shared by all three bridges, so --host and --port
    /// behave identically everywhere. Bridge-specific flags are declared by the
    /// caller and read back out of Extra.
    /// </summary>
    public sealed class BridgeOptions
    {
        public string Host = "127.0.0.1";
        public int Port = 27015;
        public bool ShowHelp;
        public readonly Dictionary<string, string> Extra = new Dictionary<string, string>(StringComparer.Ordinal);

        /// <summary>
        /// Parses argv. Returns false and writes to stderr on a bad argument;
        /// the caller then exits non-zero.
        /// </summary>
        /// <param name="knownExtraFlags">Bridge-specific flags that take a value.</param>
        /// <param name="knownBoolFlags">
        /// Bridge-specific flags that stand alone. They are recorded in Extra
        /// with the value "true", so Has() sees them. Declaring these
        /// explicitly is what stops "--quiet --motion swipe" from silently
        /// swallowing "--motion" as the value of "--quiet".
        /// </param>
        public static bool TryParse(
            string[] args,
            ICollection<string> knownExtraFlags,
            ICollection<string> knownBoolFlags,
            out BridgeOptions options)
        {
            options = new BridgeOptions();
            for (int i = 0; i < args.Length; i++)
            {
                string a = args[i];
                if (a == "--help" || a == "-h" || a == "/?")
                {
                    options.ShowHelp = true;
                    return true;
                }

                if (!a.StartsWith("--", StringComparison.Ordinal))
                {
                    Console.Error.WriteLine("bridge: unexpected argument '" + a + "'.");
                    return false;
                }

                string name = a.Substring(2);
                string value = null;
                bool hadEquals = false;

                int eq = name.IndexOf('=');
                if (eq >= 0)
                {
                    value = name.Substring(eq + 1);
                    name = name.Substring(0, eq);
                    hadEquals = true;
                }

                // A declared boolean flag never consumes the next token.
                if (!hadEquals && knownBoolFlags != null && knownBoolFlags.Contains(name))
                {
                    options.Extra[name] = "true";
                    continue;
                }

                if (!hadEquals && i + 1 < args.Length && !args[i + 1].StartsWith("--", StringComparison.Ordinal))
                {
                    value = args[++i];
                }

                if (value == null)
                {
                    Console.Error.WriteLine("bridge: option '--" + name + "' needs a value.");
                    return false;
                }

                if (name == "host") { options.Host = value; continue; }

                if (name == "port")
                {
                    int p;
                    if (!int.TryParse(value, NumberStyles.Integer, CultureInfo.InvariantCulture, out p) || p < 1 || p > 65535)
                    {
                        Console.Error.WriteLine("bridge: --port must be 1..65535, got '" + value + "'.");
                        return false;
                    }
                    options.Port = p;
                    continue;
                }

                if (knownExtraFlags != null && knownExtraFlags.Contains(name))
                {
                    options.Extra[name] = value;
                    continue;
                }

                Console.Error.WriteLine("bridge: unknown option '--" + name + "'.");
                return false;
            }

            IPAddress parsed;
            if (!IPAddress.TryParse(options.Host, out parsed))
            {
                Console.Error.WriteLine("bridge: --host must be a literal IPv4 address, got '" + options.Host + "'.");
                return false;
            }
            return true;
        }

        public string GetString(string name, string fallback)
        {
            string v;
            return Extra.TryGetValue(name, out v) ? v : fallback;
        }

        public bool TryGetFloat(string name, float fallback, out float value)
        {
            value = fallback;
            string v;
            if (!Extra.TryGetValue(name, out v)) return true;

            float parsed;
            if (!float.TryParse(v, NumberStyles.Float, CultureInfo.InvariantCulture, out parsed))
            {
                Console.Error.WriteLine("bridge: --" + name + " must be a number, got '" + v + "'.");
                return false;
            }
            value = parsed;
            return true;
        }

        public bool Has(string name) { return Extra.ContainsKey(name); }
    }

    // ------------------------------------------------------------- lifecycle

    /// <summary>
    /// Ctrl+C, console close and process exit all have to end in one bye and
    /// exactly one bye. This wires all three to a single flag.
    /// </summary>
    public sealed class ShutdownGuard
    {
        private volatile bool _stop;
        private readonly ManualResetEventSlim _stopped = new ManualResetEventSlim(false);

        public bool StopRequested { get { return _stop; } }

        public void Install()
        {
            Console.CancelKeyPress += delegate (object s, ConsoleCancelEventArgs e)
            {
                // Cancel the default kill so the main loop can send bye first.
                e.Cancel = true;
                Request();
            };

            AppDomain.CurrentDomain.ProcessExit += delegate
            {
                Request();
                _stopped.Wait(500);
            };
        }

        public void Request() { _stop = true; }

        /// <summary>Called by the main loop once bye is on the wire.</summary>
        public void SignalStopped() { _stopped.Set(); }
    }

    /// <summary>
    /// A fixed-rate loop that does not drift. Sleeping 1000/rate ms each tick
    /// accumulates whatever the scheduler adds; this sleeps until the next
    /// absolute deadline instead.
    /// </summary>
    public sealed class RateLimiter
    {
        private readonly MonotonicClock _clock;
        private double _next;
        private double _period;

        public RateLimiter(MonotonicClock clock, int hz)
        {
            _clock = clock;
            SetRate(hz);
            _next = _clock.NowSeconds;
        }

        public void SetRate(int hz)
        {
            if (hz < 1) hz = 1;
            if (hz > 240) hz = 240;
            _period = 1.0 / hz;
        }

        /// <summary>Blocks until the next tick is due. Returns that tick's time.</summary>
        public double WaitNext()
        {
            _next += _period;
            double now = _clock.NowSeconds;
            if (_next < now - _period) _next = now; // fell far behind, resynchronise
            int sleep = (int)Math.Round((_next - now) * 1000.0);
            if (sleep > 0) Thread.Sleep(sleep);
            return _clock.NowSeconds;
        }
    }
}
