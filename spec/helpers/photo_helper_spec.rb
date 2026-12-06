# frozen_string_literal: true

require "spec_helper"

describe PhotoHelper do
  context "url_for_photo" do
    it "gives a proper url" do
      notice = Fabricate.create(:notice)
      photo = notice.photos.first

      expect(helper.url_for_photo(photo)).to eql("https://images.weg.li/cdn-cgi/image/width=1280,height=1280,fit=scale-down,metadata=none,quality=90/storage/#{photo.key}")
      expect(helper.url_for_photo(photo, text: "Test")).to eql("https://images.weg.li/cdn-cgi/image/width=1280,height=1280,fit=scale-down,metadata=none,quality=90,draw=%28%28text%3D%27Test%27%2Cfont%3D%28url%3D%27https%3A%2F%2Fwww.weg.li%2Ffonts%2FRoboto-Regular.ttf%27%29%2Ccolor%3Dwhite%2Cbottom%3D6%2Cleft%3D6%29%29/storage/#{photo.key}")
      expect(helper.url_for_photo(photo, metadata: true)).to eql("https://images.weg.li/cdn-cgi/image/width=1280,height=1280,fit=scale-down,metadata=keep,quality=90/storage/#{photo.key}")
      expect(helper.url_for_photo(photo, size: :original)).to match("/active_storage/blobs/redirect")
    end
  end
end
