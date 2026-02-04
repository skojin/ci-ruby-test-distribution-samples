# frozen_string_literal: true

require "spec_helper"

RSpec.describe "Test 30s #4" do
  it "takes 30 seconds" do
    sleep 30
    expect(true).to be true
  end
end
