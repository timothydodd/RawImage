using Avalonia.Media.Imaging;
using System;
using System.Runtime.InteropServices;

namespace RawImage.Services;

/// <summary>
/// Creates bitmaps for decoded images, whose dimensions come from files and can't be trusted.
/// </summary>
public static class PixelBuffer
{
    /// <summary>
    /// Creates an empty BGRA bitmap. Avalonia returns one with no memory behind it when the size is over
    /// 2 GB, so that has to be refused before anything writes to it.
    /// </summary>
    public static WriteableBitmap Create(int width, int height, Avalonia.Platform.AlphaFormat alphaFormat)
    {
        if (width <= 0 || height <= 0 || (long)width * height * 4 > int.MaxValue)
            throw new InvalidOperationException($"Can't open an image of {width} x {height} pixels");

        return new WriteableBitmap(
            new Avalonia.PixelSize(width, height),
            new Avalonia.Vector(96, 96),
            Avalonia.Platform.PixelFormat.Bgra8888,
            alphaFormat);
    }

    /// <summary>
    /// Copies tightly packed BGRA pixels into a new bitmap. Throws if the array doesn't match the
    /// dimensions, since both can come from a damaged file.
    /// </summary>
    public static WriteableBitmap ToBitmap(byte[] bgra, int width, int height, Avalonia.Platform.AlphaFormat alphaFormat)
    {
        if ((long)width * height * 4 != bgra.Length)
            throw new InvalidOperationException("Image dimensions don't match its pixel data");

        var bitmap = Create(width, height, alphaFormat);
        using var fb = bitmap.Lock();
        for (int y = 0; y < height; y++)
            Marshal.Copy(bgra, y * width * 4, fb.Address + (nint)y * fb.RowBytes, width * 4);

        return bitmap;
    }
}
