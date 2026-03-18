# frozen_string_literal: true

require "spec_helper"

RSpec.describe LidAngleSensor::AngleProcessor do
  # Deterministic time source for testing
  let(:fake_time) { [0.0] }
  let(:time_source) { -> { fake_time[0] } }
  let(:processor) { described_class.new(time_source: time_source) }

  def advance_time(seconds)
    fake_time[0] += seconds
  end

  describe "#update" do
    context "on the first call" do
      it "initializes smoothed angle to the raw value" do
        result = processor.update(90.0)
        expect(result[:angle]).to eq(90.0)
      end

      it "returns zero velocity" do
        result = processor.update(90.0)
        expect(result[:velocity]).to eq(0.0)
      end
    end

    context "with no movement" do
      before do
        processor.update(90.0)
        advance_time(0.016)
      end

      it "returns near-zero velocity when angle does not change" do
        result = processor.update(90.0)
        expect(result[:velocity]).to be < 0.01
      end
    end

    context "with steady movement" do
      it "reports positive velocity when angle changes significantly" do
        processor.update(90.0)

        # Simulate slow lid opening over multiple frames
        20.times do |i|
          advance_time(0.016)
          processor.update(90.0 + (i * 2.0))
        end

        result = processor.update(90.0 + 40.0)
        expect(result[:velocity]).to be > 0.0
      end
    end

    context "with movement below threshold" do
      it "treats sub-threshold changes as no movement" do
        processor.update(90.0)
        advance_time(0.016)

        # 0.01 degree change is below the default 0.5° threshold
        result = processor.update(90.01)
        expect(result[:velocity]).to eq(0.0)
      end
    end

    context "with pathological time delta" do
      it "skips updates when dt > 1.0 second" do
        processor.update(90.0)
        advance_time(5.0) # massive jump
        result = processor.update(120.0)
        # Should have skipped — velocity stays at 0
        expect(result[:velocity]).to eq(0.0)
      end

      it "skips updates when dt <= 0" do
        processor.update(90.0)
        # No time advance
        result = processor.update(120.0)
        expect(result[:velocity]).to eq(0.0)
      end
    end

    context "velocity decay after movement stops" do
      it "decays velocity to near-zero over multiple idle frames" do
        # Build up velocity
        processor.update(90.0)
        10.times do |i|
          advance_time(0.016)
          processor.update(90.0 + i * 5.0)
        end

        peak_velocity = processor.smoothed_velocity
        expect(peak_velocity).to be > 0.0

        # Now hold still for many frames
        30.times do
          advance_time(0.016)
          processor.update(processor.smoothed_angle)
        end

        expect(processor.smoothed_velocity).to be < (peak_velocity * 0.1)
      end
    end
  end

  describe "#reset!" do
    it "clears all state" do
      processor.update(90.0)
      advance_time(0.016)
      processor.update(100.0)

      processor.reset!

      expect(processor.smoothed_angle).to eq(0.0)
      expect(processor.smoothed_velocity).to eq(0.0)
    end
  end

  describe "custom parameters" do
    it "accepts overridden smoothing constants" do
      custom = described_class.new(
        time_source: time_source,
        angle_smoothing: 0.5,
        movement_threshold: 0.1
      )

      custom.update(90.0)
      advance_time(0.016)
      result = custom.update(91.0)

      # With 50% smoothing the angle should track faster
      expect(result[:angle]).to be > 90.3
    end
  end
end
