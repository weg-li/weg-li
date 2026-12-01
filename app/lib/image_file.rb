# frozen_string_literal: true

module ImageFile
  module_function

  # MiniMagick strips a trailing newline from stdout, which corrupts raw pixel
  # data that happens to end in 0x0A; its block form yields the output untouched.
  def convert_binary
    tool = MiniMagick.convert
    yield tool
    output = nil
    tool.call { |stdout, _stderr, _status| output = stdout }
    output
  end

  # Width and height after EXIF orientation, read from the header only.
  def dimensions(path)
    width, height, orientation = MiniMagick.identify do |identify|
      identify.ping
      identify.format "%w %h %[orientation]"
      identify << "#{path}[0]"
    end.split
    width = width.to_i
    height = height.to_i
    orientation.start_with?("Left", "Right") ? [height, width] : [width, height]
  end
end
