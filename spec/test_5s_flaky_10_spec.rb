# frozen_string_literal: true

require "spec_helper"

RSpec.describe "Test 5s flaky #10" do
  it "takes 5 seconds" do
    sleep 5
    expect(rand > 0.5).to be true
  end
end
