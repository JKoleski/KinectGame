// MultiBodyWire
//
// Checks the --multi wire contract in docs/PROTOCOL.md without a sensor.
//
//   dotnet run --project bridge/Tests/MultiBodyWire
//       Packet builder only: six bodies, sizes, shared ts, i/n, the n=0
//       marker, and that the body and hello encodings are unchanged.
//
//   dotnet run --project bridge/Tests/MultiBodyWire -- --capture <SimBridge.exe> [--players N] [--seconds S]
//       Also launches SimBridge --multi --players N on a free loopback port,
//       listens for S seconds and checks the real stream against the roster
//       script documented in bridge/README.md.

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;
using KinectBridge;

internal static class Program
{
    private static int Main(string[] args)
    {
        try
        {
            BuilderChecks();
            string exe = null;
            int players = 4;
            double seconds = 12.0;
            for (int i = 0; i < args.Length; i++)
            {
                if (args[i] == "--capture" && i + 1 < args.Length) exe = System.IO.Path.GetFullPath(args[++i]);
                else if (args[i] == "--players" && i + 1 < args.Length) players = int.Parse(args[++i], CultureInfo.InvariantCulture);
                else if (args[i] == "--seconds" && i + 1 < args.Length) seconds = double.Parse(args[++i], CultureInfo.InvariantCulture);
            }
            if (exe != null) CaptureChecks(exe, players, seconds);
            return 0;
        }
        catch (Exception ex)
        {
            Console.Error.WriteLine("FAIL: " + ex.Message);
            return 1;
        }
    }

    // ------------------------------------------------------------ builder

    private static void BuilderChecks()
    {
        // Non-multi output is unchanged: these literals are what the bridges
        // sent before mbody existed.
        BodyFrame golden = new BodyFrame();
        golden.Clear();
        golden.Ts = 1737480000123;
        golden.Tracked = true;
        golden.Bid = 1;
        golden.Set(GenericJoint.Head, 0.02f, 0.61f, 2.1f, JointState.Tracked);
        golden.Set(GenericJoint.HandLeft, -0.3f, -0.02f, 1.95f, JointState.Inferred);
        Check(Json.Body(golden) ==
            "{\"t\":\"body\",\"ts\":1737480000123,\"tracked\":true,\"bid\":1,\"j\":{\"head\":[0.02,0.61,2.1,2],\"hand_left\":[-0.3,-0.02,1.95,1]}}",
            "body packet encoding unchanged");
        BodyFrame empty = new BodyFrame();
        empty.Clear();
        empty.Ts = 5;
        Check(Json.Body(empty) == "{\"t\":\"body\",\"ts\":5,\"tracked\":false,\"bid\":0}", "untracked body unchanged");

        // hello: old fields byte-identical, bodies appended.
        Check(Json.Hello(HelloInfo.KinectV2("2.0")) ==
            "{\"t\":\"hello\",\"proto\":1,\"dev\":\"kinect_v2\",\"sdk\":\"2.0\",\"rate\":30,\"fov\":[70.6,60],\"depth\":[512,424],\"min_dist\":0.5,\"max_dist\":4.5,\"seated\":true,\"bodies\":6}",
            "v2 hello");
        using (JsonDocument d = JsonDocument.Parse(Json.Hello(HelloInfo.KinectV1("1.8.0"))))
            Check(d.RootElement.GetProperty("bodies").GetInt32() == 2, "v1 hello bodies");

        // Six bodies, every joint present, worst-case number widths: the
        // largest mbody any bridge can build. v2 solves 25 joints but only
        // the eleven generic ones are ever sent.
        MultiBodySet set = new MultiBodySet();
        for (int b = 0; b < MultiBodySet.MaxBodies; b++)
        {
            BodyFrame f = set.Add(int.MaxValue - b);
            for (int j = 0; j < JointNames.Count; j++)
                f.Set((GenericJoint)j, -1.23456f - j, -1.23456f, -4.56789f, JointState.Inferred);
        }
        Check(set.Add(99) == null, "set capped at six");

        const long Ts = long.MaxValue;
        List<string> packets = new List<string>();
        Json.MBodies(Ts, set, packets);
        Check(packets.Count == 6, "one mbody per body");
        int largest = 0;
        for (int i = 0; i < packets.Count; i++)
        {
            int size = Encoding.UTF8.GetByteCount(packets[i]);
            if (size > largest) largest = size;
            Check(size < BridgeSender.MaxDatagramBytes, "mbody under 1200 bytes");
            using (JsonDocument d = JsonDocument.Parse(packets[i]))
            {
                JsonElement r = d.RootElement;
                Check(r.GetProperty("t").GetString() == "mbody", "type");
                Check(r.GetProperty("ts").GetInt64() == Ts, "shared ts");
                Check(r.GetProperty("bid").GetInt32() == int.MaxValue - i, "bid");
                Check(r.GetProperty("i").GetInt32() == i, "index");
                Check(r.GetProperty("n").GetInt32() == 6, "count");
                JsonElement j = r.GetProperty("j");
                int joints = 0;
                foreach (JsonProperty p in j.EnumerateObject())
                {
                    joints++;
                    Check(p.Value.GetArrayLength() == 4 && p.Value[3].GetInt32() == 1, "joint [x,y,z,state]");
                }
                Check(joints == JointNames.Count, "all eleven joints");
            }
        }

        // The j object is byte-identical to the body packet's.
        BodyFrame copy = new BodyFrame();
        copy.CopyFrom(golden);
        string m = Json.MBody(golden.Ts, 0, 1, copy);
        string bodyJ = Json.Body(golden);
        Check(m.Substring(m.IndexOf(",\"j\":", StringComparison.Ordinal)) ==
              bodyJ.Substring(bodyJ.IndexOf(",\"j\":", StringComparison.Ordinal)), "same joint encoding as body");
        Check(m == "{\"t\":\"mbody\",\"ts\":1737480000123,\"bid\":1,\"i\":0,\"n\":1,\"j\":{\"head\":[0.02,0.61,2.1,2],\"hand_left\":[-0.3,-0.02,1.95,1]}}",
            "mbody literal");

        // Nobody tracked: a single n=0 marker.
        set.Clear();
        Json.MBodies(42, set, packets);
        Check(packets.Count == 1 && packets[0] == "{\"t\":\"mbody\",\"ts\":42,\"n\":0}", "n=0 marker");

        Console.WriteLine("MultiBodyWire builder: PASS (largest mbody " + largest + " bytes, limit " +
            BridgeSender.MaxDatagramBytes + ")");
    }

    // ------------------------------------------------------------ capture

    private sealed class Frame
    {
        public long Ts;
        public int BodyBid;
        public bool BodyTracked;
        public int N = -1;
        public readonly List<int> Indices = new List<int>();
        public readonly List<int> Bids = new List<int>();
        public readonly List<double> HandMinusHead = new List<double>();
        public double ArrivalSeconds;
    }

    private static void CaptureChecks(string exe, int players, double seconds)
    {
        using (UdpClient listener = new UdpClient(new IPEndPoint(IPAddress.Loopback, 0)))
        {
            int port = ((IPEndPoint)listener.Client.LocalEndPoint).Port;
            listener.Client.ReceiveTimeout = 500;

            ProcessStartInfo psi = new ProcessStartInfo(exe,
                "--port " + port + " --multi --players " + players + " --quiet --duration " +
                seconds.ToString(CultureInfo.InvariantCulture));
            psi.UseShellExecute = false;
            psi.RedirectStandardError = true;
            Process proc = Process.Start(psi);
            Stopwatch sw = Stopwatch.StartNew();

            List<Frame> frames = new List<Frame>();
            Dictionary<long, Frame> byTs = new Dictionary<long, Frame>();
            int helloBodies = -1, largest = 0, datagrams = 0;
            bool bye = false;
            List<string> samples = new List<string>();

            try
            {
                while (!bye && sw.Elapsed.TotalSeconds < seconds + 5)
                {
                    byte[] data;
                    IPEndPoint from = new IPEndPoint(IPAddress.Any, 0);
                    try { data = listener.Receive(ref from); }
                    catch (SocketException) { continue; }
                    datagrams++;
                    if (data.Length > largest) largest = data.Length;
                    Check(data.Length < BridgeSender.MaxDatagramBytes, "live datagram under 1200 bytes");
                    string json = Encoding.UTF8.GetString(data);
                    using (JsonDocument d = JsonDocument.Parse(json))
                    {
                        JsonElement r = d.RootElement;
                        string t = r.GetProperty("t").GetString();
                        if (t == "hello") helloBodies = r.GetProperty("bodies").GetInt32();
                        else if (t == "bye") bye = true;
                        else if (t == "body")
                        {
                            Frame f = new Frame();
                            f.Ts = r.GetProperty("ts").GetInt64();
                            f.BodyBid = r.GetProperty("bid").GetInt32();
                            f.BodyTracked = r.GetProperty("tracked").GetBoolean();
                            f.ArrivalSeconds = sw.Elapsed.TotalSeconds;
                            Check(!byTs.ContainsKey(f.Ts), "one body packet per ts");
                            frames.Add(f);
                            byTs[f.Ts] = f;
                        }
                        else if (t == "mbody")
                        {
                            long ts = r.GetProperty("ts").GetInt64();
                            Frame f;
                            Check(byTs.TryGetValue(ts, out f), "mbody ts matches a body packet");
                            Check(frames[frames.Count - 1] == f, "mbody follows its own frame's body packet");
                            int n = r.GetProperty("n").GetInt32();
                            Check(f.N < 0 || f.N == n, "n constant within a frame");
                            f.N = n;
                            if (n > 0)
                            {
                                f.Indices.Add(r.GetProperty("i").GetInt32());
                                f.Bids.Add(r.GetProperty("bid").GetInt32());
                                JsonElement j = r.GetProperty("j");
                                f.HandMinusHead.Add(j.GetProperty("hand_right")[1].GetDouble() - j.GetProperty("head")[1].GetDouble());
                            }
                            if (samples.Count < 3 && (n == 0 || r.GetProperty("i").GetInt32() == 0)) samples.Add(json);
                        }
                    }
                }
            }
            finally
            {
                if (!proc.WaitForExit(3000))
                {
                    proc.Kill();
                    proc.WaitForExit();
                }
            }

            Check(bye, "bye received");
            Check(proc.ExitCode == 0, "SimBridge exit code 0");
            Check(helloBodies == players, "hello.bodies equals --players");
            Check(frames.Count > 0, "frames received");

            HashSet<int> bids = new HashSet<int>();
            bool sawRaise = false;
            int maxN = 0, minN = int.MaxValue;
            // The final frame can race the bye; ignore it.
            for (int k = 0; k < frames.Count - 1; k++)
            {
                Frame f = frames[k];
                Check(f.N >= 0, "every frame has mbody packets");
                if (f.N > 0)
                {
                    Check(f.Indices.Count == f.N, "all n mbody packets arrived");
                    for (int i = 0; i < f.N; i++) Check(f.Indices[i] == i, "i runs 0..n-1 in order");
                    Check(!f.BodyTracked || f.Bids.Contains(f.BodyBid), "locked body is among the mbody packets");
                    foreach (int b in f.Bids) bids.Add(b);
                    foreach (double d in f.HandMinusHead) if (d > 0.1) sawRaise = true;
                }
                if (f.N > maxN) maxN = f.N;
                if (f.N < minN) minN = f.N;
            }

            Check(maxN == players, "all players visible at some point");
            Check(sawRaise, "join gesture (hand above head) seen");
            int expectedBids = players;
            if (players >= 3 && seconds > 7.6) { expectedBids++; Check(minN <= players - 1, "occlusion drops a body"); }
            if (players >= 4 && seconds > 10.6) expectedBids++;
            Check(bids.Count == expectedBids, "bid count " + bids.Count + " expected " + expectedBids +
                " (returning players get new bids, crossers keep theirs)");

            Console.WriteLine("MultiBodyWire capture: PASS (--players " + players + ", " + datagrams +
                " datagrams, " + frames.Count + " frames, bids {" + string.Join(",", bids) + "}, n " + minN + ".." + maxN +
                ", largest " + largest + " bytes)");
            foreach (string s in samples) Console.WriteLine("  " + s);
        }
    }

    private static void Check(bool condition, string name)
    {
        if (!condition) throw new Exception("MultiBodyWire: " + name);
    }
}
