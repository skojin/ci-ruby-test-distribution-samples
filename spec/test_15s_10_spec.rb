# frozen_string_literal: true

require "spec_helper"

RSpec.describe "Test 15s #10" do
  it "takes 15 seconds" do
    sleep 15
    expect(true).to be true
  end
end
