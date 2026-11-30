## Speech in a separate process, reached over a pipe from two threads, so the main thread never waits for it.
##
## The engine's Windows TTS synthesizes inside DisplayServer.process_events, which only runs on the main thread,
## so calling tts_speak from a GDScript thread would still stall the game.
##
## Lines to the process: S <utterance> <voice or -> <volume> <rate> <base64 text>, X to stop.
## Lines from it: V <voice> <language>, R when ready, D <utterance> when done, E on failure. Z means it exited.
extends RefCounted

const NO_VOICE := "-"

const WINDOWS_SCRIPT := """
$ErrorActionPreference = 'Stop'
function Decode($text) { [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($text)) }
try {
	Add-Type -AssemblyName System.Speech
	$synth = New-Object System.Speech.Synthesis.SpeechSynthesizer
	$synth.SetOutputToDefaultAudioDevice()
	foreach ($voice in $synth.GetInstalledVoices()) {
		if ($voice.Enabled) {
			$name = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($voice.VoiceInfo.Name))
			[Console]::Out.WriteLine('V ' + $name + ' ' + $voice.VoiceInfo.Culture.Name)
		}
	}
	[Console]::Out.WriteLine('R')
	$reader = New-Object IO.StreamReader([Console]::OpenStandardInput())
	$pending = $reader.ReadLineAsync()
	$prompt = $null
	$utterance = ''
	while ($true) {
		if ($pending.IsCompleted) {
			$line = $pending.Result
			if ($null -eq $line) { break }
			$parts = $line.Split(' ')
			if ($parts[0] -eq 'S') {
				$synth.SpeakAsyncCancelAll()
				if ($parts[2] -ne '-') { $synth.SelectVoice((Decode $parts[2])) }
				$synth.Volume = [int]$parts[3]
				$synth.Rate = [int]$parts[4]
				$utterance = $parts[1]
				$prompt = $synth.SpeakAsync((Decode $parts[5]))
			} elseif ($parts[0] -eq 'X') {
				$synth.SpeakAsyncCancelAll()
				$prompt = $null
			}
			$pending = $reader.ReadLineAsync()
		}
		if ($null -ne $prompt -and $prompt.IsCompleted) {
			[Console]::Out.WriteLine('D ' + $utterance)
			$prompt = $null
		}
		Start-Sleep -Milliseconds 30
	}
} catch {
	[Console]::Out.WriteLine('E')
}
"""

var _stdio: FileAccess
var _stderr: FileAccess
var _pid := -1
var _reader: Thread
var _writer: Thread
var _lock := Mutex.new()
var _wake := Semaphore.new()
var _outbox: PackedStringArray = []
var _inbox: PackedStringArray = []
var _closing := false


## The executable and arguments that run WINDOWS_SCRIPT. PowerShell and System.Speech ship with Windows.
## The encoded form takes the whole script as one argument, with nothing for the command line to misquote.
static func windows_command() -> Array:
	return ["powershell.exe", PackedStringArray([
		"-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
		"-EncodedCommand", Marshalls.raw_to_base64(WINDOWS_SCRIPT.to_utf16_buffer()),
	])]


func start(path: String, arguments: PackedStringArray) -> bool:
	var pipe := OS.execute_with_pipe(path, arguments)
	if pipe.is_empty():
		return false
	_stdio = pipe["stdio"]
	_stderr = pipe["stderr"]
	_pid = int(pipe["pid"])
	_reader = Thread.new()
	_reader.start(_read_loop)
	_writer = Thread.new()
	_writer.start(_write_loop)
	return true


func speak(utterance: int, voice: String, volume: int, rate: int, text: String) -> void:
	_send("S %d %s %d %d %s" % [utterance, voice if not voice.is_empty() else NO_VOICE, volume, rate,
		Marshalls.utf8_to_base64(text)])


func stop() -> void:
	_send("X")


## The lines that arrived since the last call. Never waits.
func take_lines() -> PackedStringArray:
	_lock.lock()
	var lines := _inbox
	_inbox = PackedStringArray()
	_lock.unlock()
	return lines


## Killing the process ends the reader's blocking read, so joining it cannot hang.
func close() -> void:
	if _pid < 0:
		return
	_lock.lock()
	_closing = true
	_lock.unlock()
	_wake.post()
	_writer.wait_to_finish()
	OS.kill(_pid)
	_reader.wait_to_finish()
	_pid = -1


func _send(line: String) -> void:
	_lock.lock()
	_outbox.append(line)
	_lock.unlock()
	_wake.post()


func _write_loop() -> void:
	while true:
		_wake.wait()
		_lock.lock()
		var closing := _closing
		var lines := _outbox
		_outbox = PackedStringArray()
		_lock.unlock()
		if closing:
			return
		for line: String in lines:
			_stdio.store_line(line)
			_stdio.flush()


func _read_loop() -> void:
	while true:
		var line := _stdio.get_line().strip_edges()
		if _stdio.get_error() != OK:
			break
		_lock.lock()
		_inbox.append(line)
		_lock.unlock()
	_lock.lock()
	_inbox.append("Z")
	_lock.unlock()
