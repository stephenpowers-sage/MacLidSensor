# frozen_string_literal: true

require "spec_helper"

RSpec.describe LidAngleSensor::CreakAudioEngine do
  # Use a non-existent WAV path to avoid actual audio playback in tests
  let(:engine) { described_class.new(wav_path: "/tmp/test_creak.wav") }

  describe "#initialize" do
    it "starts in a stopped state" do
      expect(engine).not_to be_running
    end

    it "initializes gain at 0.0" do
      expect(engine.current_gain).to eq(0.0)
    end

    it "initializes rate at 1.0" do
      expect(engine.current_rate).to eq(1.0)
    end
  end

  describe "#start / #stop" do
    it "toggles running state" do
      engine.start
      expect(engine).to be_running

      engine.stop
      expect(engine).not_to be_running
    end

    it "is idempotent" do
      engine.start
      engine.start # no error
      expect(engine).to be_running

      engine.stop
      engine.stop # no error
      expect(engine).not_to be_running
    end
  end

  describe "#update" do
    context "gain computation" do
      it "returns 0.0 for velocity below deadzone" do
        engine.update(velocity: 0.5)
        expect(engine.current_gain).to eq(0.0)
      end

      it "returns high gain for slow movement (5 deg/s)" do
        engine.update(velocity: 5.0)
        expect(engine.current_gain).to be > 0.5
      end

      it "returns near-zero gain for fast movement (100+ deg/s)" do
        engine.update(velocity: 150.0)
        expect(engine.current_gain).to be < 0.05
      end

      it "returns intermediate gain for medium velocity" do
        engine.update(velocity: 30.0)
        expect(engine.current_gain).to be_between(0.1, 0.9)
      end
    end

    context "rate computation" do
      it "returns minimum rate for zero velocity" do
        engine.update(velocity: 0.0)
        expect(engine.current_rate).to be_within(0.01).of(0.80)
      end

      it "returns maximum rate near velocity-quiet threshold" do
        engine.update(velocity: 100.0)
        expect(engine.current_rate).to be_within(0.01).of(1.10)
      end
    end
  end

  describe "gain curve monotonicity" do
    it "decreases gain as velocity increases from VELOCITY_FULL to VELOCITY_QUIET" do
      gains = (10..100).step(10).map do |v|
        engine.update(velocity: v.to_f)
        engine.current_gain
      end

      # Each subsequent gain should be <= previous (monotonically decreasing)
      gains.each_cons(2) do |a, b|
        expect(b).to be <= a
      end
    end
  end
end
