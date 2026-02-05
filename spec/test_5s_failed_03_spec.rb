# frozen_string_literal: true

require "spec_helper"

RSpec.describe "Test 5s failed #3" do
  it "takes 5 seconds" do
    sleep 5
    expect(false).to be true
  end
end
