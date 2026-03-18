# frozen_string_literal: true

module LidAngleSensor
  # Generates a theremin-like sine-wave tone whose frequency is mapped to the
  # lid angle and whose volume is modulated by angular velocity.
  #
  # Limitations in Ruby:
  #   - Real-time audio synthesis requires a low-latency audio callback.
  #     Ruby's GVL (Global VM Lock) makes sample-level synthesis unreliable.
  #   - This implementation writes a short WAV buffer to a temp file and plays
  #     it via `afplay`. This produces audible stepping rather than a smooth
  #     continuous tone. For production use, a C extension using AudioToolbox
  #     or the `coreaudio` gem is strongly recommended.
  #
  # Safety:
  #   - Temp files are created in Dir.tmpdir with restrictive permissions.
  #   - No user input reaches shell commands.
  class ThereminAudioEngine
    include Logging

    # Frequency range (Hz)
    MIN_FREQ  = 110.0  # A2
    MAX_FREQ  = 440.0  # A4

    # Angle range (degrees)
    MIN_ANGLE = 0.0
    MAX_ANGLE = 135.0

    # Volume constants
    BASE_VOLUME      = 0.6
    VELOCITY_BOOST   = 0.4
    VELOCITY_FULL    = 8.0
    VELOCITY_QUIET   = 80.0

    # Audio constants
    SAMPLE_RATE = 44_100
    TONE_DURATION = 0.15 # seconds per buffer chunk

    attr_reader :running, :current_frequency, :current_volume

    alias running? running

    def initialize
      @running = false
      @current_frequency = MIN_FREQ
      @current_volume = BASE_VOLUME
      @pid = nil
      @phase = 0.0
    end

    def start
      return if @running

      logger.info("ThereminAudioEngine starting")
      @running = true
    end

    def stop
      return unless @running

      logger.info("ThereminAudioEngine stopping")
      stop_playback
      @running = false
    end

    # Update tone based on smoothed angle and velocity.
    def update(angle:, velocity:)
      @current_frequency = map_angle_to_frequency(angle)
      @current_volume = compute_volume(velocity)

      play_tone_chunk if @running && @current_volume > 0.01
    end

    private

    def map_angle_to_frequency(angle)
      normalized = ((angle - MIN_ANGLE) / (MAX_ANGLE - MIN_ANGLE)).clamp(0.0, 1.0)
      ratio = normalized**0.7 # slight compression for musicality
      MIN_FREQ + ratio * (MAX_FREQ - MIN_FREQ)
    end

    def compute_volume(velocity)
      boost = 0.0
      if velocity > 0.0
        t = (velocity / VELOCITY_QUIET).clamp(0.0, 1.0)
        s = t * t * (3.0 - 2.0 * t)
        boost = (1.0 - s) * VELOCITY_BOOST
      end
      (BASE_VOLUME + boost).clamp(0.0, 1.0)
    end

    def play_tone_chunk
      return if playing?

      samples = generate_sine_samples
      wav_data = pack_wav(samples)

      require "tempfile"
      tmp = Tempfile.new(["theremin", ".wav"])
      tmp.binmode
      tmp.write(wav_data)
      tmp.close

      require "shellwords"
      @pid = Process.spawn(
        "afplay #{Shellwords.escape(tmp.path)}",
        [:out, :err] => "/dev/null"
      )
      # Clean up temp file after playback finishes
      Thread.new do
        Process.waitpid(@pid) rescue nil
        tmp.unlink rescue nil
        @pid = nil
      end
    rescue => e
      logger.error("Theremin playback error: #{e.message}")
    end

    def generate_sine_samples
      num_samples = (SAMPLE_RATE * TONE_DURATION).to_i
      samples = Array.new(num_samples)
      phase_inc = 2.0 * Math::PI * @current_frequency / SAMPLE_RATE
      vol = @current_volume * 0.25 # prevent clipping

      num_samples.times do |i|
        samples[i] = (Math.sin(@phase) * vol)
        @phase += phase_inc
        @phase -= 2.0 * Math::PI if @phase >= 2.0 * Math::PI
      end

      samples
    end

    # Minimal 16-bit mono WAV file packing.
    def pack_wav(float_samples)
      num = float_samples.size
      int_samples = float_samples.map { |s| (s * 32_767).round.clamp(-32_768, 32_767) }
      data = int_samples.pack("v*") # 16-bit LE

      byte_rate = SAMPLE_RATE * 2 # 16-bit mono
      header = [
        "RIFF",
        36 + data.bytesize,     # ChunkSize
        "WAVE",
        "fmt ",
        16,                     # Subchunk1Size (PCM)
        1,                      # AudioFormat (PCM)
        1,                      # NumChannels
        SAMPLE_RATE,            # SampleRate
        byte_rate,              # ByteRate
        2,                      # BlockAlign
        16,                     # BitsPerSample
        "data",
        data.bytesize           # Subchunk2Size
      ]

      header_bin = header[0].encode("ASCII") +
                   [header[1]].pack("V") +
                   header[2].encode("ASCII") +
                   header[3].encode("ASCII") +
                   [header[4], header[5], header[6], header[7],
                    header[8], header[9], header[10]].pack("VvvVVvv") +
                   header[11].encode("ASCII") +
                   [header[12]].pack("V")

      header_bin + data
    end

    def playing?
      return false unless @pid

      Process.waitpid(@pid, Process::WNOHANG).nil?
    rescue Errno::ECHILD, Errno::ESRCH
      false
    end

    def stop_playback
      return unless @pid

      begin
        Process.kill("TERM", @pid)
        Process.waitpid(@pid)
      rescue Errno::ESRCH, Errno::ECHILD
        # Already exited
      end
      @pid = nil
    end
  end
end
