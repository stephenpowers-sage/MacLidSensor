#!/usr/bin/env ruby
# frozen_string_literal: true

# Generates a synthetic "creaky door" WAV loop.
#
# Technique: filtered noise bursts with resonant peaks that mimic the
# stick-slip friction of a rusty hinge. Multiple resonant bands are
# amplitude-modulated at a low rate to create the characteristic
# stuttering creak.

OUTPUT_PATH = File.expand_path("../assets/CREAK_LOOP.wav", __dir__)
SAMPLE_RATE = 44_100
DURATION     = 4.0          # seconds — will loop seamlessly
NUM_SAMPLES  = (SAMPLE_RATE * DURATION).to_i

# --- Resonant band-pass filter (2nd-order IIR) ---
class BandPass
  def initialize(center_freq, q, sample_rate)
    w0 = 2.0 * Math::PI * center_freq / sample_rate
    alpha = Math.sin(w0) / (2.0 * q)

    @b0 =  alpha
    @b1 =  0.0
    @b2 = -alpha
    @a0 =  1.0 + alpha
    @a1 = -2.0 * Math.cos(w0)
    @a2 =  1.0 - alpha

    # Normalise
    @b0 /= @a0; @b1 /= @a0; @b2 /= @a0
    @a1 /= @a0; @a2 /= @a0

    @x1 = @x2 = @y1 = @y2 = 0.0
  end

  def process(x)
    y = @b0 * x + @b1 * @x1 + @b2 * @x2 - @a1 * @y1 - @a2 * @y2
    @x2 = @x1; @x1 = x
    @y2 = @y1; @y1 = y
    y
  end
end

# --- Generate white noise ---
rng = Random.new(42) # deterministic seed for reproducibility
noise = Array.new(NUM_SAMPLES) { rng.rand(-1.0..1.0) }

# --- Resonant filter banks (characteristic creak frequencies) ---
bands = [
  BandPass.new(320,  12, SAMPLE_RATE),  # low creak body
  BandPass.new(640,  15, SAMPLE_RATE),  # mid creak
  BandPass.new(1100, 18, SAMPLE_RATE),  # upper creak
  BandPass.new(1800, 10, SAMPLE_RATE),  # high squeak
  BandPass.new(2400,  8, SAMPLE_RATE),  # sibilance
]

band_gains = [1.0, 0.7, 0.5, 0.3, 0.15]

# --- Amplitude modulation (stick-slip stuttering) ---
# Multiple LFOs at slightly inharmonic rates create irregular creaking
lfo_freqs = [3.7, 5.3, 8.9, 13.1]  # Hz

samples = Array.new(NUM_SAMPLES, 0.0)

NUM_SAMPLES.times do |i|
  t = i.to_f / SAMPLE_RATE

  # Compute LFO envelope (product of half-rectified sines)
  envelope = 1.0
  lfo_freqs.each do |f|
    val = Math.sin(2.0 * Math::PI * f * t)
    envelope *= [val, 0.0].max  # half-rectify
  end
  # Shape the envelope to make it more percussive
  envelope = envelope**0.6

  # Filter the noise through each band and sum
  n = noise[i]
  sample = 0.0
  bands.each_with_index do |bp, bi|
    sample += bp.process(n) * band_gains[bi]
  end

  samples[i] = sample * envelope
end

# --- Normalise to prevent clipping ---
peak = samples.map(&:abs).max
samples.map! { |s| s / peak * 0.85 } if peak > 0

# --- Crossfade loop ends for seamless looping ---
fade_samples = (SAMPLE_RATE * 0.05).to_i  # 50ms crossfade
fade_samples.times do |i|
  alpha = i.to_f / fade_samples
  # Fade in at start
  samples[i] *= alpha
  # Fade out at end
  samples[NUM_SAMPLES - 1 - i] *= alpha
end

# --- Write WAV ---
def pack_wav(samples, sample_rate)
  int_samples = samples.map { |s| (s * 32_767).round.clamp(-32_768, 32_767) }
  data = int_samples.pack("v*")

  byte_rate = sample_rate * 2  # 16-bit mono
  header = "RIFF" +
    [36 + data.bytesize].pack("V") +
    "WAVE" +
    "fmt " +
    [16, 1, 1, sample_rate, byte_rate, 2, 16].pack("VvvVVvv") +
    "data" +
    [data.bytesize].pack("V")

  header + data
end

require "fileutils"
FileUtils.mkdir_p(File.dirname(OUTPUT_PATH))

File.binwrite(OUTPUT_PATH, pack_wav(samples, SAMPLE_RATE))

puts "Generated #{DURATION}s creak loop (#{NUM_SAMPLES} samples, #{File.size(OUTPUT_PATH)} bytes)"
puts "  → #{OUTPUT_PATH}"
