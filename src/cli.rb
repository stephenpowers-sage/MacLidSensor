# frozen_string_literal: true

module LidAngleSensor
  # Command-line interface that ties the sensor, processor, and audio engines
  # together in a polling loop.
  #
  # Replaces the Cocoa GUI with a terminal-based display.
  class CLI
    include Logging

    POLL_INTERVAL = 0.016 # ~60 Hz, matching the Obj-C NSTimer

    def initialize(audio_mode: :creak, wav_path: nil)
      @audio_mode = audio_mode
      @wav_path = wav_path
      @running = false
    end

    def run
      puts "LidAngleSensor v#{VERSION}"
      puts "Audio mode: #{@audio_mode}"
      puts "Press Ctrl-C to exit.\n\n"

      sensor = HidSensor.new
      unless sensor.available?
        $stderr.puts "ERROR: Lid angle sensor not found on this device."
        $stderr.puts "This requires a MacBook with a lid angle sensor (2019+ 16-inch or newer)."
        exit 1
      end

      processor = AngleProcessor.new
      engine = build_engine

      @running = true
      trap_signals(sensor, engine)

      engine.start
      logger.info("Polling sensor at #{(1.0 / POLL_INTERVAL).round} Hz")

      loop do
        break unless @running

        begin
          raw_angle = sensor.lid_angle
          result = processor.update(raw_angle)
          angle = result[:angle]
          velocity = result[:velocity]

          update_engine(engine, angle: angle, velocity: velocity)
          print_status(angle, velocity, engine)
        rescue SensorReadError => e
          logger.warn("Sensor read error: #{e.message}")
          print "\r  Read Error — retrying...".ljust(60)
        end

        sleep POLL_INTERVAL
      end
    ensure
      engine&.stop
      sensor&.close
      puts "\nSensor closed. Goodbye."
    end

    private

    def build_engine
      case @audio_mode
      when :creak
        CreakAudioEngine.new(wav_path: @wav_path)
      when :theremin
        ThereminAudioEngine.new
      else
        raise ArgumentError, "Unknown audio mode: #{@audio_mode}"
      end
    end

    def update_engine(engine, angle:, velocity:)
      case engine
      when CreakAudioEngine
        engine.update(velocity: velocity)
      when ThereminAudioEngine
        engine.update(angle: angle, velocity: velocity)
      end
    end

    def print_status(angle, velocity, engine)
      status = lid_status(angle)
      vel_str = format("%5.1f", velocity)

      extra = case engine
              when CreakAudioEngine
                format("Gain: %.2f  Rate: %.2f", engine.current_gain, engine.current_rate)
              when ThereminAudioEngine
                format("Freq: %.1f Hz  Vol: %.2f", engine.current_frequency, engine.current_volume)
              else
                ""
              end

      print format("\r  %6.1f°  |  Vel: %s deg/s  |  %s  |  %s",
                    angle, vel_str, status, extra).ljust(80)
      $stdout.flush
    end

    def lid_status(angle)
      case angle
      when 0...5    then "Closed"
      when 5...45   then "Slightly open"
      when 45...90  then "Partially open"
      when 90...120 then "Mostly open"
      else               "Fully open"
      end
    end

    def trap_signals(sensor, engine)
      %w[INT TERM].each do |sig|
        Signal.trap(sig) do
          @running = false
        end
      end
    end
  end
end
