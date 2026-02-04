# frozen_string_literal: true

require "spec_helper"

RSpec.describe "Test 60s #2" do
  it "takes 60 seconds" do
    sleep 60
    expect(true).to be true
  end
end
