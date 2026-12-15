# frozen_string_literal: true

require "spec_helper"

RSpec.describe "veryfi.gemspec" do
  let(:gemspec) { Gem::Specification.load(File.expand_path("../veryfi.gemspec", __dir__)) }

  it "packages every file under lib/" do
    lib_files = Dir.glob("lib/**/*.rb", base: File.expand_path("..", __dir__))

    expect(lib_files - gemspec.files).to be_empty
  end

  it "only lists files that exist" do
    root = File.expand_path("..", __dir__)

    expect(gemspec.files.reject { |f| File.exist?(File.join(root, f)) }).to be_empty
  end
end
