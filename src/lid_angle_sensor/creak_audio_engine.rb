# frozen_string_literal: true

module LidAngleSensor
  # Plays a looping creak WAV file with velocity-dependent volume.
  #
  # Limitations in Ruby:
  #   - macOS AVFoundation / AVAudioEngine is not accessible from Ruby without
  #     a native extension. Instead we shell out to `afplay` for playback.
  #   - `afplay` does not support real-time volume/rate ramping. We approximate
  #     the original behaviour by starting/stopping playback based on whether
  #     the lid is moving within the "creak zone" (slow movement).
  #   - For a production-quality version, a native C extension or use of the
  #     `coreaudio` gem would be required.
  #
  # Safety:
  #   - The WAV file path is validated and shell-escaped before execution.
  #   - No user-supplied data reaches the shell command.
  class CreakAudioEngine
    include Logging

    # Velocity mapping constants (match Obj-C implementation)
    DEADZONE       = 1.0   # deg/s — below: silent
    VELOCITY_FULL  = 10.0  # deg/s — max creak volume at/under this
    VELOCITY_QUIET = 100.0 # deg/s — silent at/above this

    attr_reader :running, :current_gain, :current_rate, :wav_path

    alias running? running

    # +wav_path+ — absolute path to a WAV file to loop.
    # Falls back to a bundled default if present.
    def initialize(wav_path: nil)
      @wav_path = wav_path || default_wav_path
      @running = false
      @pid = nil
      @current_gain = 0.0
      @current_rate = 1.0

      validate_wav_path!
    end

    def start
      return if @running

      logger.info("CreakAudioEngine starting")
      @running = true
      start_playback
    end

    def stop
      return unless @running

      logger.info("CreakAudioEngine stopping")
      stop_playback
      @running = false
    end

    # Update audio based on current velocity.
    # Returns the computed gain (0.0–1.0).
    def update(velocity:)
      speed = velocity.abs

      @current_gain = compute_gain(speed)
      @current_rate = compute_rate(speed)

      # Simple approximation: play when gain > threshold, stop otherwise
      if @running
        if @current_gain > 0.05
          start_playback unless playing?
        else
          stop_playback
        end
      end

      @current_gain
    end

    def playing?
      return false unless @pid

      Process.waitpid(@pid, Process::WNOHANG).nil?
    rescue Errno::ECHILD, Errno::ESRCH
      false
    end

    private

    def compute_gain(speed)
      return 0.0 if speed < DEADZONE

      e0 = [VELOCITY_FULL - 0.5, 0.0].max
      e1 = VELOCITY_QUIET + 0.5
      t = [[((speed - e0) / (e1 - e0)), 0.0].max, 1.0].min
      s = t * t * (3.0 - 2.0 * t) # smoothstep
      gain = 1.0 - s
      gain.clamp(0.0, 1.0)
    end

    def compute_rate(speed)
      min_rate = 0.80
      max_rate = 1.10
      normalized = (speed / VELOCITY_QUIET).clamp(0.0, 1.0)
      (min_rate + normalized * (max_rate - min_rate)).clamp(min_rate, max_rate)
    end

    def start_playback
      return if playing?

      # afplay supports --volume (0.0–1.0) and --rate
      # We use Shellwords.escape to prevent injection even though
      # the path comes from our own code.
      require "shellwords"
      escaped_path = Shellwords.escape(@wav_path)
      vol = @current_gain.clamp(0.0, 1.0)
      rate = @current_rate.clamp(0.5, 2.0)

      @pid = Process.spawn(
        "afplay --volume #{vol} --rate #{rate} #{escaped_path}",
        [:out, :err] => "/dev/null"
      )
      logger.debug("afplay started (pid=#{@pid}, vol=#{vol}, rate=#{rate})")
    rescue Errno::ENOENT => e
      logger.error("afplay not found: #{e.message}")
      raise AudioError, "afplay not found — is this macOS?"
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

    def default_wav_path
      File.expand_path("../../assets/CREAK_LOOP.wav", __dir__)
    end

    def validate_wav_path!
      return if File.file?(@wav_path.to_s)

      logger.warn("WAV file not found at #{@wav_path}. " \
                   "Audio will not play until a valid file is provided.")
    end
  end
end
