# frozen_string_literal: true

require "spec_helper"

describe Scheduled::SftpExchangeCheckJob do
  let(:connector) { instance_double(SftpConnector) }

  before do
    allow(SftpConnector).to receive(:create).with("wuppertal").and_return(connector)
  end

  it "reports stale exchange folders" do
    allow(connector).to receive(:entries).and_return(%w[2026_12_18 recent])

    expect_any_instance_of(described_class).to receive(:notify).with(
      "SFTP exchange directory contains folders older than 2 days: 2026_12_18",
    )

    described_class.perform_now
  end

  it "reports when no stale exchange folders exist" do
    allow(connector).to receive(:entries).and_return([])

    expect_any_instance_of(described_class).to receive(:notify).with(
      "SFTP exchange directory check OK: no folders older than 2 days.",
    )

    described_class.perform_now
  end
end
