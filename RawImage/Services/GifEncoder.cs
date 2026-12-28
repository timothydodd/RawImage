using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;

namespace RawImage.Services;

/// <summary>
/// Single-frame GIF writer. Images with few enough colors are stored exactly; others get a median-cut
/// palette with Floyd-Steinberg dithering. Pixels less than half opaque become transparent.
/// </summary>
internal static class GifEncoder
{
    private const int MaxCodes = 4096;

    public static byte[] Encode(byte[] bgra, int width, int height)
    {
        if (width > ushort.MaxValue || height > ushort.MaxValue)
            throw new InvalidOperationException("GIF images can't be larger than 65535 pixels on a side");

        bool transparent = false;
        for (int i = 3; i < bgra.Length && !transparent; i += 4)
            transparent = bgra[i] < 128;

        // The transparent color takes the last palette slot.
        int maxColors = transparent ? 255 : 256;
        var indices = new byte[width * height];
        var palette = MapExact(bgra, indices, maxColors);
        if (palette == null)
        {
            palette = MedianCut(bgra, maxColors);
            Dither(bgra, width, height, palette, indices);
        }

        int transparentIndex = palette.Count;
        if (transparent)
        {
            palette.Add(0);
            for (int i = 0; i < indices.Length; i++)
            {
                if (bgra[i * 4 + 3] < 128)
                    indices[i] = (byte)transparentIndex;
            }
        }

        int bits = 1;
        while (1 << bits < palette.Count)
            bits++;

        using var output = new MemoryStream();
        output.Write("GIF89a"u8);
        WriteUInt16(output, width);
        WriteUInt16(output, height);
        output.WriteByte((byte)(0x80 | 0x70 | (bits - 1))); // Global color table, 8 bits per channel
        output.WriteByte(0);
        output.WriteByte(0);

        for (int i = 0; i < 1 << bits; i++)
        {
            int color = i < palette.Count ? palette[i] : 0;
            output.WriteByte((byte)(color >> 16));
            output.WriteByte((byte)(color >> 8));
            output.WriteByte((byte)color);
        }

        if (transparent)
            output.Write([0x21, 0xF9, 4, 1, 0, 0, (byte)transparentIndex, 0]);

        output.WriteByte(0x2C);
        WriteUInt16(output, 0);
        WriteUInt16(output, 0);
        WriteUInt16(output, width);
        WriteUInt16(output, height);
        output.WriteByte(0);

        WriteLzw(output, indices, Math.Max(2, bits));
        output.WriteByte(0x3B);
        return output.ToArray();
    }

    private static void WriteUInt16(Stream output, int value)
    {
        output.WriteByte((byte)value);
        output.WriteByte((byte)(value >> 8));
    }

    private static int Rgb(byte[] bgra, int i) => bgra[i + 2] << 16 | bgra[i + 1] << 8 | bgra[i];

    /// <summary>Returns null if the image has more than <paramref name="maxColors"/> colors.</summary>
    private static List<int>? MapExact(byte[] bgra, byte[] indices, int maxColors)
    {
        var palette = new List<int>();
        var lookup = new Dictionary<int, byte>();
        for (int i = 0; i < indices.Length; i++)
        {
            if (bgra[i * 4 + 3] < 128)
                continue;

            int color = Rgb(bgra, i * 4);
            if (!lookup.TryGetValue(color, out var index))
            {
                if (palette.Count == maxColors)
                    return null;
                index = (byte)palette.Count;
                lookup[color] = index;
                palette.Add(color);
            }
            indices[i] = index;
        }
        return palette;
    }

    private sealed class Bucket
    {
        public long Count, R, G, B;

        public double Channel(int channel) => (double)(channel == 0 ? R : channel == 1 ? G : B) / Count;
    }

    private static List<int> MedianCut(byte[] bgra, int maxColors)
    {
        // Group colors by their top 5 bits per channel, keeping the true average of each group.
        var histogram = new Bucket?[1 << 15];
        for (int i = 0; i < bgra.Length; i += 4)
        {
            if (bgra[i + 3] < 128)
                continue;

            int key = bgra[i + 2] >> 3 << 10 | bgra[i + 1] >> 3 << 5 | bgra[i] >> 3;
            var bucket = histogram[key] ??= new Bucket();
            bucket.Count++;
            bucket.R += bgra[i + 2];
            bucket.G += bgra[i + 1];
            bucket.B += bgra[i];
        }

        var boxes = new List<(Bucket[] Items, int Channel, double Score)> { Measure(histogram.OfType<Bucket>().ToArray()) };
        while (boxes.Count < maxColors)
        {
            int widest = 0;
            for (int i = 1; i < boxes.Count; i++)
            {
                if (boxes[i].Score > boxes[widest].Score)
                    widest = i;
            }

            var (items, channel, score) = boxes[widest];
            if (score <= 0)
                break;

            Array.Sort(items, (a, b) => a.Channel(channel).CompareTo(b.Channel(channel)));
            long half = items.Sum(b => b.Count) / 2;
            long seen = items[0].Count;
            int split = 1;
            while (split < items.Length - 1 && seen < half)
                seen += items[split++].Count;

            boxes[widest] = Measure(items[..split]);
            boxes.Add(Measure(items[split..]));
        }

        return boxes.Select(box =>
        {
            long count = box.Items.Sum(b => b.Count);
            return (int)(box.Items.Sum(b => b.R) / count) << 16
                | (int)(box.Items.Sum(b => b.G) / count) << 8
                | (int)(box.Items.Sum(b => b.B) / count);
        }).ToList();
    }

    /// <summary>Finds the channel with the widest range. Score weighs that range by how many pixels it affects.</summary>
    private static (Bucket[] Items, int Channel, double Score) Measure(Bucket[] items)
    {
        int widest = 0;
        double range = 0;
        for (int channel = 0; channel < 3; channel++)
        {
            double min = items.Min(b => b.Channel(channel));
            double max = items.Max(b => b.Channel(channel));
            if (max - min > range)
                (widest, range) = (channel, max - min);
        }
        return (items, widest, items.Length < 2 ? 0 : range * Math.Sqrt(items.Sum(b => b.Count)));
    }

    private static void Dither(byte[] bgra, int width, int height, List<int> palette, byte[] indices)
    {
        // Nearest palette entry per 5-bit-per-channel color, filled in as needed.
        var nearest = new short[1 << 15];
        Array.Fill(nearest, (short)-1);

        // Errors for this row and the next, 3 channels per pixel, with a spare pixel on each side.
        var current = new int[(width + 2) * 3];
        var next = new int[(width + 2) * 3];

        for (int y = 0; y < height; y++)
        {
            for (int x = 0; x < width; x++)
            {
                int i = (y * width + x) * 4;
                if (bgra[i + 3] < 128)
                    continue;

                int e = (x + 1) * 3;
                int r = Math.Clamp(bgra[i + 2] + current[e] / 16, 0, 255);
                int g = Math.Clamp(bgra[i + 1] + current[e + 1] / 16, 0, 255);
                int b = Math.Clamp(bgra[i] + current[e + 2] / 16, 0, 255);

                int key = r >> 3 << 10 | g >> 3 << 5 | b >> 3;
                int index = nearest[key];
                if (index < 0)
                    nearest[key] = (short)(index = FindNearest(palette, r, g, b));

                indices[y * width + x] = (byte)index;
                int color = palette[index];
                Spread(e, r - (color >> 16));
                Spread(e + 1, g - (color >> 8 & 255));
                Spread(e + 2, b - (color & 255));
            }

            (current, next) = (next, current);
            Array.Clear(next);
        }

        void Spread(int e, int error)
        {
            current[e + 3] += error * 7;
            next[e - 3] += error * 3;
            next[e] += error * 5;
            next[e + 3] += error;
        }
    }

    private static int FindNearest(List<int> palette, int r, int g, int b)
    {
        int best = 0, bestDistance = int.MaxValue;
        for (int i = 0; i < palette.Count; i++)
        {
            int dr = r - (palette[i] >> 16), dg = g - (palette[i] >> 8 & 255), db = b - (palette[i] & 255);
            int distance = dr * dr + dg * dg + db * db;
            if (distance < bestDistance)
                (best, bestDistance) = (i, distance);
        }
        return best;
    }

    private static void WriteLzw(Stream output, byte[] indices, int minCodeSize)
    {
        int clear = 1 << minCodeSize;
        int end = clear + 1;
        int codeSize = minCodeSize + 1;
        int nextCode = end + 1;
        var codes = new Dictionary<int, int>();

        var block = new byte[255];
        int blockLength = 0;
        uint pending = 0;
        int pendingBits = 0;

        output.WriteByte((byte)minCodeSize);
        Emit(clear);

        int prefix = indices[0];
        for (int i = 1; i < indices.Length; i++)
        {
            int key = prefix << 8 | indices[i];
            if (codes.TryGetValue(key, out int code))
            {
                prefix = code;
                continue;
            }

            Emit(prefix);
            if (nextCode < MaxCodes)
            {
                // Widen once the code just added no longer fits.
                if (nextCode == 1 << codeSize)
                    codeSize++;
                codes[key] = nextCode++;
            }
            else
            {
                Emit(clear);
                codes.Clear();
                codeSize = minCodeSize + 1;
                nextCode = end + 1;
            }
            prefix = indices[i];
        }

        Emit(prefix);
        // The decoder adds one more entry after that code, which can widen the end code.
        if (nextCode == 1 << codeSize && codeSize < 12)
            codeSize++;
        Emit(end);

        if (pendingBits > 0)
            PutByte((byte)pending);
        FlushBlock();
        output.WriteByte(0);

        void Emit(int code)
        {
            pending |= (uint)code << pendingBits;
            pendingBits += codeSize;
            while (pendingBits >= 8)
            {
                PutByte((byte)pending);
                pending >>= 8;
                pendingBits -= 8;
            }
        }

        void PutByte(byte value)
        {
            block[blockLength++] = value;
            if (blockLength == block.Length)
                FlushBlock();
        }

        void FlushBlock()
        {
            if (blockLength == 0)
                return;
            output.WriteByte((byte)blockLength);
            output.Write(block, 0, blockLength);
            blockLength = 0;
        }
    }
}
