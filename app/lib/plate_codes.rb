# frozen_string_literal: true

require "json"

# Keeps config/data/plates.json in step with the Kraftfahrt-Bundesamt's list of
# assignable area codes ("Kfz-Kennzeichen Deutschland"), published as a two-column PDF.
class PlateCodes
  SOURCE = "https://www.kba.de/SharedDocs/Downloads/DE/Presse/kfz_kennzeichenliste_faltblatt.pdf?__blob=publicationFile"

  # A code at the start of a column (line start or a wide gap), 1 to 3 capitals, a wide gap,
  # then the name: words separated by single spaces, so the next column is not included.
  ENTRY = /(?:\A|\s{2,})([A-ZÄÖÜ]{1,3})\s{2,}(\S+(?: \S+)*)/

  # Codes and names from `pdftotext -layout` output of the KBA list.
  def self.parse(text)
    text.each_line.with_object({}) do |line, codes|
      line.chomp.scan(ENTRY) do |code, name|
        codes[code] ||= name.gsub(/\s+\d\)/, "").delete_suffix(",").strip
      end
    end
  end

  # Adds the entries to plates.json text without reformatting existing lines: each new
  # line goes before the first existing code that sorts after it.
  def self.insert(json, additions)
    lines = json.split("\n", -1)
    additions.sort_by { |code, _| sort_key(code) }.reverse_each do |code, name|
      entry = "  #{JSON.generate(code)}: #{JSON.generate(name)},"
      index = lines.index { |line| (existing = line[/\A\s*"([^"]+)":/, 1]) && sort_key(existing) > sort_key(code) }
      unless index
        index = lines.rindex { |line| line.lstrip.start_with?('"') }
        lines[index] = "#{lines[index]},"
        entry = entry.delete_suffix(",")
        index += 1
      end
      lines.insert(index, entry)
    end
    lines.join("\n")
  end

  # plates.json sorts umlauts like their base letter, e.g. AÖ among the A codes.
  def self.sort_key(code)
    code.tr("ÄÖÜ", "AOU")
  end
end
