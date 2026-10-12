using System;
using System.Text;
using System.Text.Json;
using KinectBridge;

internal static class Program
{
    private static int Main()
    {
        byte[] source = new byte[BodyIndexMask.SourceWidth * BodyIndexMask.SourceHeight];
        byte[] labels = new byte[BodyIndexMask.Width * BodyIndexMask.Height];
        byte[] bits = new byte[BodyIndexMask.ByteCount];
        int[] counts = new int[6];
        for (int i = 0; i < source.Length; i++) source[i] = 255;

        FillBlock(source, 0, 0, 3);
        FillBlock(source, 1, 0, 3);
        FillBlock(source, 2, 0, 2); // another person must stay out
        FillBlock(source, 63, 52, 3); // last bit proves row and tail order

        BodyIndexMask.Downsample(source, labels, counts);
        BodyIndexMask.Pack(labels, 3, bits);
        Check(bits.Length == 424, "packed byte count");
        Check(bits[0] == 0x03, "LSB-first first two pixels");
        Check((bits[BodyIndexMask.ByteCount - 1] & 0x80) != 0, "last pixel");
        Check((bits[0] & 0x04) == 0, "other body excluded");

        string wire = Json.Silhouette(123456789, 7, BodyIndexMask.Width, BodyIndexMask.Height, bits);
        Check(Encoding.UTF8.GetByteCount(wire) < BridgeSender.MaxDatagramBytes, "UDP size");
        using (JsonDocument doc = JsonDocument.Parse(wire))
        {
            JsonElement root = doc.RootElement;
            Check(root.GetProperty("t").GetString() == "silhouette", "type");
            Check(root.GetProperty("ts").GetInt64() == 123456789, "timestamp");
            Check(root.GetProperty("bid").GetInt32() == 7, "stable body ID");
            Check(root.GetProperty("w").GetInt32() == 64 && root.GetProperty("h").GetInt32() == 53, "dimensions");
            byte[] decoded = Convert.FromBase64String(root.GetProperty("bits").GetString());
            Check(decoded.Length == bits.Length && decoded[0] == bits[0] &&
                decoded[decoded.Length - 1] == bits[bits.Length - 1], "base64 round trip");
        }

        HelloInfo v2 = HelloInfo.KinectV2("2.0");
        v2.Silhouette = true;
        using (JsonDocument doc = JsonDocument.Parse(Json.Hello(v2)))
            Check(doc.RootElement.GetProperty("silhouette").GetBoolean(), "real v2 mask capability");
        using (JsonDocument doc = JsonDocument.Parse(Json.Hello(HelloInfo.Sim())))
        {
            JsonElement ignored;
            Check(!doc.RootElement.TryGetProperty("silhouette", out ignored), "simulation has no mask capability");
        }

        foreach (string size in new[] { "64x53", "48x40", "32x27" })
        {
            int width, height;
            Check(BodyIndexMask.TrySize(size, out width, out height), "mask size " + size);
            byte[] scaled = new byte[width * height];
            byte[] packed = new byte[BodyIndexMask.PackedByteCount(width, height)];
            BodyIndexMask.Downsample(source, scaled, counts, width, height);
            BodyIndexMask.Pack(scaled, 3, packed, width, height);
            string packet = Json.Silhouette(long.MaxValue, int.MaxValue, width, height, packed);
            Check(Encoding.UTF8.GetByteCount(packet) < BridgeSender.MaxDatagramBytes,
                "UDP size " + size);
            using (JsonDocument doc = JsonDocument.Parse(packet))
            {
                Check(doc.RootElement.GetProperty("w").GetInt32() == width &&
                    doc.RootElement.GetProperty("h").GetInt32() == height,
                    "explicit mask dimensions " + size);
            }
        }
        int ignoredWidth, ignoredHeight;
        Check(!BodyIndexMask.TrySize("512x424", out ignoredWidth, out ignoredHeight),
            "full resolution rejected");

        ushort[] depth = new ushort[source.Length];
        byte[] slots = new byte[source.Length];
        for (int i = 0; i < slots.Length; i++) slots[i] = 255;
        int seedX = 256, seedY = 212;
        for (int dy = -4; dy <= 4; dy++)
            for (int dx = -4; dx <= 4; dx++)
            {
                int i = (seedY + dy) * BodyIndexMask.SourceWidth + seedX + dx;
                depth[i] = 1500;
                slots[i] = 2;
            }
        float centerX, centerY;
        ushort centerDepth;
        Check(HandDepthCentroid.TryFind(depth, slots, 2, seedX, seedY, 1500,
            out centerX, out centerY, out centerDepth) &&
            centerX == seedX && centerY == seedY && centerDepth == 1500,
            "tracked hand centroid");
        Check(!HandDepthCentroid.TryFind(depth, slots, 1, seedX, seedY, 1500,
            out centerX, out centerY, out centerDepth), "other body rejected");
        Check(!HandDepthCentroid.TryFind(depth, slots, 2, seedX, seedY, 1800,
            out centerX, out centerY, out centerDepth), "unrelated depth rejected");
        Check(!HandDepthCentroid.TryFind(depth, slots, 2, 0, 0, 1500,
            out centerX, out centerY, out centerDepth), "image edge rejected");

        Console.WriteLine("Silhouette wire: PASS (" + Encoding.UTF8.GetByteCount(wire) + " bytes)");
        return 0;
    }

    private static void FillBlock(byte[] source, int x, int y, byte bodySlot)
    {
        for (int dy = 0; dy < 8; dy++)
            for (int dx = 0; dx < 8; dx++)
                source[(y * 8 + dy) * BodyIndexMask.SourceWidth + x * 8 + dx] = bodySlot;
    }

    private static void Check(bool condition, string name)
    {
        if (!condition) throw new Exception("Silhouette wire failed: " + name);
    }
}
