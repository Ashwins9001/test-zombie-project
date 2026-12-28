# Text-to-speech for the cutscene voiceovers (Windows 10/11, no installs).
# Reads a JSON job list [{"voice": "Mark", "ssml": "<speak ...>", "out": "C:/.../x.wav"}, ...]
# and writes one WAV per entry with the Windows OneCore voices.
# Called by tools/gen_voices.py; you don't normally run it by hand.
param([string]$Jobs)
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$null = [Windows.Media.SpeechSynthesis.SpeechSynthesizer, Windows.Media.SpeechSynthesis, ContentType = WindowsRuntime]
$null = [Windows.Storage.Streams.DataReader, Windows.Storage.Streams, ContentType = WindowsRuntime]
$asTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
	$_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
function Await($op, [Type]$type) {
	$t = $asTask.MakeGenericMethod($type).Invoke($null, @($op))
	$t.Wait() | Out-Null
	return $t.Result
}
$synth = New-Object Windows.Media.SpeechSynthesis.SpeechSynthesizer
$voices = [Windows.Media.SpeechSynthesis.SpeechSynthesizer]::AllVoices
foreach ($job in (Get-Content -Raw -Encoding UTF8 $Jobs | ConvertFrom-Json)) {
	$v = $voices | Where-Object { $_.DisplayName -like "*$($job.voice)*" } | Select-Object -First 1
	if ($v) { $synth.Voice = $v }
	$stream = Await ($synth.SynthesizeSsmlToStreamAsync($job.ssml)) ([Windows.Media.SpeechSynthesis.SpeechSynthesisStream])
	$size = [uint32]$stream.Size
	$reader = New-Object Windows.Storage.Streams.DataReader($stream.GetInputStreamAt(0))
	Await ($reader.LoadAsync($size)) ([uint32]) | Out-Null
	$bytes = New-Object byte[] $size
	$reader.ReadBytes($bytes)
	[IO.File]::WriteAllBytes($job.out, $bytes)
	$reader.Dispose()
	$stream.Dispose()
	Write-Output "wrote $($job.out)"
}
