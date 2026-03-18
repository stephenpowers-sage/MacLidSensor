# frozen_string_literal: true

module LidAngleSensor
  # Pure-logic class that converts a stream of raw lid-angle readings into
  # smoothed angle, angular velocity, and audio-parameter values.
  #
  # This class has NO side effects (no I/O, no FFI, no audio). It exists to
  # make the core DSP logic deterministic and fully testable.
  #
  # Design mirrors the Objective-C CreakAudioEngine / ThereminAudioEngine
  # velocity pipeline:
  #   1. Exponential smoothing on raw angle → smoothed angle
  #   2. Velocity = |Δ(smoothed_angle)| / Δt, with movement threshold
  #   3. Velocity smoothing (EMA) + decay when still
  #   4. Timeout-based additional decay
  class AngleProcessor
    include Logging

    # Tunable constants — defaults match the Obj-C implementation.
    DEFAULTS = {
      angle_smoothing:    0.05,  # Heavy low-pass on raw angle (5 % new)
      velocity_smoothing: 0.3,   # Moderate EMA on velocity
      movement_threshold: 0.5,   # Minimum Δangle to count as movement (degrees)
      velocity_decay:     0.5,   # Multiplicative decay when no movement
      additional_decay:   0.8,   # Extra decay after timeout
      movement_timeout:   0.050  # Seconds before extra decay kicks in
    }.freeze

    attr_reader :smoothed_angle, :smoothed_velocity
    attr_reader :last_movement_time, :last_update_time

    # +time_source+ is a callable returning a monotonic Float (seconds).
    # Defaults to Process.clock_gettime(Process::CLOCK_MONOTONIC).
    def initialize(time_source: nil, **overrides)
      opts = DEFAULTS.merge(overrides)

      @alpha_angle    = opts[:angle_smoothing]
      @alpha_velocity = opts[:velocity_smoothing]
      @movement_threshold = opts[:movement_threshold]
      @velocity_decay     = opts[:velocity_decay]
      @additional_decay   = opts[:additional_decay]
      @movement_timeout   = opts[:movement_timeout]

      @time_source = time_source || -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }

      @smoothed_angle   = 0.0
      @last_angle       = 0.0
      @smoothed_velocity = 0.0
      @first_update     = true
      @last_update_time  = @time_source.call
      @last_movement_time = @last_update_time
    end

    # Feed a new raw angle reading. Returns a Hash of computed values:
    #   { angle: Float, velocity: Float }
    def update(raw_angle)
      now = @time_source.call

      if @first_update
        @smoothed_angle = raw_angle
        @last_angle = raw_angle
        @last_update_time = now
        @last_movement_time = now
        @first_update = false
        return result_hash
      end

      dt = now - @last_update_time
      if dt <= 0 || dt > 1.0
        # Skip pathological time deltas (clock jump, app backgrounded, etc.)
        logger.debug("Skipping update: dt=#{dt}")
        @last_update_time = now
        return result_hash
      end

      # Stage 1: exponential smoothing on raw angle
      @smoothed_angle = (@alpha_angle * raw_angle) +
                        ((1.0 - @alpha_angle) * @smoothed_angle)

      # Stage 2: compute instantaneous velocity
      delta = @smoothed_angle - @last_angle
      if delta.abs < @movement_threshold
        instant_v = 0.0
      else
        instant_v = (delta.abs / dt)
        @last_angle = @smoothed_angle
      end

      # Stage 3: velocity smoothing + decay
      if instant_v > 0.0
        @smoothed_velocity = (@alpha_velocity * instant_v) +
                             ((1.0 - @alpha_velocity) * @smoothed_velocity)
        @last_movement_time = now
      else
        @smoothed_velocity *= @velocity_decay
      end

      # Stage 4: additional decay after timeout
      if (now - @last_movement_time) > @movement_timeout
        @smoothed_velocity *= @additional_decay
      end

      @last_update_time = now

      result_hash
    end

    # Reset processor state.
    def reset!
      @first_update = true
      @smoothed_angle = 0.0
      @last_angle = 0.0
      @smoothed_velocity = 0.0
    end

    private

    def result_hash
      { angle: @smoothed_angle, velocity: @smoothed_velocity }
    end
  end
end
