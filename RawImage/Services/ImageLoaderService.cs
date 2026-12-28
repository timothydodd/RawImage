using Avalonia.Media.Imaging;
using RawImage.Decoders.PsdDecoder;
using RawImage.Decoders.XnbDecoder;
using SkiaSharp;
using System;
using System.IO;
using System.Threading.Tasks;

namespace RawImage.Services;

/// <summary>
/// Result of loading an image.
/// </summary>
public class ImageLoadResult
{
    public Bitmap? Bitmap { get; set; }
    public int Width { get; set; }
    public int Height { get; set; }
    public bool IsGif { get; set; }
    public string? GifPath { get; set; }
    public bool UseNearestNeighbor { get; set; }
    public string? Error { get; set; }
}

/// <summary>
/// Service for loading various image formats.
/// </summary>
public static class ImageLoaderService
{
    private static readonly string[] SupportedExtensions = { ".jpg", ".jpeg", ".png", ".bmp", ".gif", ".webp", ".psd", ".xnb" };

    public static bool IsSupported(string path)
    {
        var ext = Path.GetExtension(path).ToLowerInvariant();
        return Array.IndexOf(SupportedExtensions, ext) >= 0;
    }

    public static Task<ImageLoadResult> LoadAsync(string path)
    {
        // All decoders here are synchronous CPU/IO work. Run on the thread pool
        // so the caller's thread (usually the UI thread) stays free.
        return Task.Run(() =>
        {
            var result = new ImageLoadResult();

            if (!File.Exists(path))
            {
                result.Error = "File not found";
                return result;
            }

            var ext = Path.GetExtension(path).ToLowerInvariant();

            try
            {
                return ext switch
                {
                    ".xnb" => LoadXnb(path),
                    ".psd" => LoadPsd(path),
                    ".gif" => LoadGif(path),
                    _ => LoadStandardImage(path, ext),
                };
            }
            catch (Exception ex)
            {
                result.Error = ex.Message;
                return result;
            }
        });
    }

    private static ImageLoadResult LoadXnb(string path)
    {
        var result = new ImageLoadResult { UseNearestNeighbor = true };

        using var stream = File.OpenRead(path);
        var imageData = XnbLoader.LoadXnb(stream);

        if (imageData == null)
        {
            result.Error = "Failed to load XNB file";
            return result;
        }

        result.Width = imageData.Width;
        result.Height = imageData.Height;
        result.Bitmap = CreateBitmapFromRgba(imageData.Pixels, imageData.Width, imageData.Height);

        return result;
    }

    private static ImageLoadResult LoadPsd(string path)
    {
        var result = new ImageLoadResult { UseNearestNeighbor = false };

        var psd = new PsdDecoder();
        var errorCode = psd.Load(path);

        if (errorCode != 0)
        {
            result.Error = $"Failed to load PSD file (error: {errorCode})";
            return result;
        }

        result.Width = psd.Width;
        result.Height = psd.Height;
        result.Bitmap = psd.GetBitmap();

        return result;
    }

    private static ImageLoadResult LoadGif(string path)
    {
        // Load GIF as standard image (first frame for animated GIFs)
        var result = new ImageLoadResult { UseNearestNeighbor = true };

        result.Bitmap = LoadAsWriteableBitmap(path);
        result.Width = result.Bitmap!.PixelSize.Width;
        result.Height = result.Bitmap.PixelSize.Height;

        return result;
    }

    private static ImageLoadResult LoadStandardImage(string path, string ext)
    {
        var result = new ImageLoadResult
        {
            UseNearestNeighbor = ext == ".png"
        };

        result.Bitmap = LoadAsWriteableBitmap(path);
        result.Width = result.Bitmap!.PixelSize.Width;
        result.Height = result.Bitmap.PixelSize.Height;

        return result;
    }

    private static WriteableBitmap LoadAsWriteableBitmap(string path)
    {
        // Decode from memory, not a stream: a damaged file can make SkiaSharp's stream wrapper throw
        // inside native code, which ends the process.
        using var data = SKData.CreateCopy(File.ReadAllBytes(path));
        using var codec = SKCodec.Create(data)
            ?? throw new InvalidDataException("Unsupported or damaged image");

        var bitmap = PixelBuffer.Create(codec.Info.Width, codec.Info.Height, Avalonia.Platform.AlphaFormat.Unpremul);

        // No color space: keep the file's pixel values as they are.
        var info = new SKImageInfo(codec.Info.Width, codec.Info.Height, SKColorType.Bgra8888, SKAlphaType.Unpremul);
        SKCodecResult decoded;
        using (var fb = bitmap.Lock())
            decoded = codec.GetPixels(info, fb.Address, fb.RowBytes, SKCodecOptions.Default);

        // A truncated file still shows the part that could be read.
        if (decoded is not (SKCodecResult.Success or SKCodecResult.IncompleteInput))
        {
            bitmap.Dispose();
            throw new InvalidDataException($"Could not decode the image ({decoded})");
        }

        return bitmap;
    }

    private static Bitmap CreateBitmapFromRgba(byte[] pixels, int width, int height)
    {
        // Convert RGBA to BGRA for Avalonia WriteableBitmap
        var bgra = new byte[pixels.Length];
        for (int i = 0; i < pixels.Length; i += 4)
        {
            // Pre-multiply alpha
            byte r = pixels[i];
            byte g = pixels[i + 1];
            byte b = pixels[i + 2];
            byte a = pixels[i + 3];

            bgra[i] = (byte)(b * a / 255);     // B
            bgra[i + 1] = (byte)(g * a / 255); // G
            bgra[i + 2] = (byte)(r * a / 255); // R
            bgra[i + 3] = a;                   // A
        }

        return PixelBuffer.ToBitmap(bgra, width, height, Avalonia.Platform.AlphaFormat.Premul);
    }
}
