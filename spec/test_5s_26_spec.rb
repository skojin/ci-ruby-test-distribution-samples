# frozen_string_literal: true

require "spec_helper"

RSpec.describe "Test 5s #26" do
  it "takes 5 seconds" do
    sleep 5
    expect(true).to be true
  end
end
