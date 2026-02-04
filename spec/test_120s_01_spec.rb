# frozen_string_literal: true

require "spec_helper"

RSpec.describe "Test 120s #1" do
  it "takes 120 seconds" do
    sleep 120
    expect(true).to be true
  end
end
