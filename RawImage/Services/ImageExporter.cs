using Avalonia.Media.Imaging;
using SkiaSharp;
using System;
using System.IO;
using System.Text;

namespace RawImage.Services;

/// <summary>
/// Encodes a bitmap as PNG, JPEG, WebP, BMP or GIF. Skia has no BMP or GIF encoder, so those are written here.
/// </summary>
public static class ImageExporter
{
    private const int Quality = 95;

    /// <param name="extension">Lowercase file extension with the dot. Anything unknown is written as PNG.</param>
    public static byte[] Encode(WriteableBitmap bitmap, string extension)
    {
        using var fb = bitmap.Lock();
        var alpha = bitmap.AlphaFormat == Avalonia.Platform.AlphaFormat.Premul ? SKAlphaType.Premul : SKAlphaType.Unpremul;
        var colorType = fb.Format == Avalonia.Platform.PixelFormat.Rgba8888 ? SKColorType.Rgba8888 : SKColorType.Bgra8888;
        var info = new SKImageInfo(fb.Size.Width, fb.Size.Height, colorType, alpha);
        using var pixmap = new SKPixmap(info, fb.Address, fb.RowBytes);

        return extension switch
        {
            ".jpg" or ".jpeg" => EncodeSkia(pixmap, SKEncodedImageFormat.Jpeg),
            ".webp" => EncodeSkia(pixmap, SKEncodedImageFormat.Webp),
            ".bmp" => EncodeBmp(ReadStraightBgra(pixmap), info.Width, info.Height),
            ".gif" => GifEncoder.Encode(ReadStraightBgra(pixmap), info.Width, info.Height),
            _ => EncodeSkia(pixmap, SKEncodedImageFormat.Png),
        };
    }

    private static byte[] EncodeSkia(SKPixmap pixmap, SKEncodedImageFormat format)
    {
        using var data = pixmap.Encode(format, Quality)
            ?? throw new InvalidOperationException($"Could not encode the image as {format}");
        return data.ToArray();
    }

    private static unsafe byte[] ReadStraightBgra(SKPixmap pixmap)
    {
        var info = new SKImageInfo(pixmap.Width, pixmap.Height, SKColorType.Bgra8888, SKAlphaType.Unpremul);
        var pixels = new byte[checked(info.Width * info.Height * 4)];
        fixed (byte* p = pixels)
        {
            if (!pixmap.ReadPixels(info, (IntPtr)p, info.Width * 4))
                throw new InvalidOperationException("Could not read the image's pixels");
        }
        return pixels;
    }

    /// <summary>Writes a 24-bit BMP. Alpha is dropped.</summary>
    private static byte[] EncodeBmp(byte[] bgra, int width, int height)
    {
        const int headerSize = 14 + 40;
        int stride = checked(width * 3 + 3) & ~3;
        int imageSize = checked(stride * height);
        var file = new byte[checked(headerSize + imageSize)];

        using (var writer = new BinaryWriter(new MemoryStream(file), Encoding.ASCII))
        {
            writer.Write((byte)'B');
            writer.Write((byte)'M');
            writer.Write(file.Length);
            writer.Write(0);
            writer.Write(headerSize);
            writer.Write(40);
            writer.Write(width);
            writer.Write(height); // Positive height: rows are stored bottom-up
            writer.Write((short)1);
            writer.Write((short)24);
            writer.Write(0);
            writer.Write(imageSize);
            writer.Write(3780); // 96 DPI in pixels per metre
            writer.Write(3780);
            writer.Write(0);
            writer.Write(0);
        }

        for (int y = 0; y < height; y++)
        {
            int src = y * width * 4;
            int dst = headerSize + (height - 1 - y) * stride;
            for (int x = 0; x < width; x++, src += 4, dst += 3)
            {
                file[dst] = bgra[src];
                file[dst + 1] = bgra[src + 1];
                file[dst + 2] = bgra[src + 2];
            }
        }

        return file;
    }
}
