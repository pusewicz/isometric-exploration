param([string]$Source, [string]$Output)

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Drawing

$sizes = 256, 64, 48, 32, 16
$picture = [System.Drawing.Image]::FromFile($Source)
$images = foreach ($size in $sizes) {
  $bitmap = New-Object System.Drawing.Bitmap $size, $size
  $canvas = [System.Drawing.Graphics]::FromImage($bitmap)
  $canvas.InterpolationMode = "HighQualityBicubic"
  $canvas.PixelOffsetMode = "HighQuality"
  $canvas.DrawImage($picture, 0, 0, $size, $size)
  $memory = New-Object System.IO.MemoryStream
  $bitmap.Save($memory, [System.Drawing.Imaging.ImageFormat]::Png)
  $canvas.Dispose()
  $bitmap.Dispose()
  , $memory.ToArray()
}
$picture.Dispose()

$writer = New-Object System.IO.BinaryWriter ([System.IO.File]::Create($Output))
$writer.Write([uint16]0)
$writer.Write([uint16]1)
$writer.Write([uint16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($index = 0; $index -lt $sizes.Count; $index++) {
  $side = [byte]($sizes[$index] % 256)
  $writer.Write($side)
  $writer.Write($side)
  $writer.Write([uint16]0)
  $writer.Write([uint16]1)
  $writer.Write([uint16]32)
  $writer.Write([uint32]$images[$index].Length)
  $writer.Write([uint32]$offset)
  $offset += $images[$index].Length
}
foreach ($image in $images) {
  $writer.Write([byte[]]$image)
}
$writer.Dispose()
