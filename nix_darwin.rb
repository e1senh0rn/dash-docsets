#!/usr/bin/env ruby

require "nokogiri"
require "sqlite3"
require "fileutils"
require "uri"

PROJECT_NAME = "nix-darwin"
DOC_URL = "https://nix-darwin.github.io/nix-darwin/manual/"

TMP_DIR = File.join("tmp", PROJECT_NAME)
TMP_DIR_SOURCE = File.join(TMP_DIR, "source")
TMP_DIR_DOCSET = File.join(TMP_DIR, "#{PROJECT_NAME}.docset")
TMP_DIR_DOCSET_DOCUMENTS = File.join(TMP_DIR_DOCSET, "Contents/Resources/Documents")

def fetch_source
  system(<<~CMD)
    wget \
      --directory-prefix=#{TMP_DIR_SOURCE} \
      --mirror #{DOC_URL} \
      --adjust-extension \
      --convert-links \
      --page-requisites \
      --no-host-directories
  CMD
end

def setup
  [
    TMP_DIR_SOURCE,
    TMP_DIR_DOCSET,
    TMP_DIR_DOCSET_DOCUMENTS,
  ].each { |dir| FileUtils.mkdir_p(dir) }
end

def cleanup
  FileUtils.rm_rf(TMP_DIR)
end

def write_html(doc, dst)
  File.open(dst, "w") { |f| f.write(doc.to_html) }
end

def write_plist(id:, name:, index_file: "index.html", js_enabled: false, url: nil)
  plist = Nokogiri::XML::Builder.new(encoding: "UTF-8") do |xml|
    xml.plist(version: "1.0") do
      xml.dict do
        xml.key("CFBundleIdentifier")
        xml.string(id)

        xml.key("CFBundleName")
        xml.string(name)

        xml.key("DocSetPlatformFamily")
        xml.string(name)

        # xml.key("DashDocSetNameShorteningFamily")
        # xml.string("nix-darwin")

        xml.key("dashIndexFilePath")
        xml.string(index_file)

        xml.key("isDashDocset")
        xml.true

        xml.key("isJavaScriptEnabled")
        js_enabled ? xml.true : xml.false

        xml.key("DashDocSetFamily")
        xml.string("dashtoc")

        if url
          xml.key("DashDocSetFallbackURL")
          xml.string(url)
        end
      end
    end
  end

  plist_file = File.join(TMP_DIR_DOCSET, "Contents/Info.plist")
  FileUtils.mkdir_p(File.dirname(plist_file))
  File.open(plist_file, "w") { |f| f.write(plist.to_xml) }
end

def setup_db
  sqlite_file = File.join(TMP_DIR_DOCSET, "Contents/Resources/docSet.dsidx")
  FileUtils.mkdir_p(File.dirname(sqlite_file))

  db = SQLite3::Database.new(sqlite_file)

  db.execute(<<~SQL)
    CREATE TABLE searchIndex(
      id INTEGER PRIMARY KEY,
      name TEXT,
      type TEXT,
      path TEXT
    )
  SQL

  db.execute(<<~SQL)
    CREATE UNIQUE INDEX anchor ON searchIndex (name, type, path)
  SQL

  db
end

def parse_html(file)
  Nokogiri::HTML(File.read(file))
end

def process_html(doc, remove_script: true)
  # [{name: "option_name", type: "Setting", path: "index.html#..."}, ...]
  toc = []
  new_doc = doc.clone

  if remove_script
    new_doc.at_css("head").css("script").each(&:remove)
  end

  # process TOC
  new_doc.css("dl.variablelist").first.css(">dt").each do |term|
    name = term.css("span.term").first.text.strip
    path = term.css("span.term a.term").first[:href]
    type = "Setting"
    toc << { name: name, path: path, type: type }

    anchor = Nokogiri::XML::Node.new("a", new_doc)
    # anchor["name"] = "//apple_ref/cpp/#{type}/#{name}"
    anchor["name"] = "//apple_ref/cpp/#{type}/#{URI.encode_www_form_component(name)}"
    anchor["class"] = "dashAnchor"
    term.css("span.term").first.prepend_child(anchor)
  end

  [toc, new_doc]
end

def copy_files
  FileUtils.mkdir_p(TMP_DIR_DOCSET_DOCUMENTS)
  FileUtils.cp_r(
    File.join(TMP_DIR_SOURCE, "nix-darwin/manual/."),
    TMP_DIR_DOCSET_DOCUMENTS,
  )
end

def populate_db(db, toc)
  sql = "INSERT INTO searchIndex (name, type, path) VALUES (?, ?, ?)"
  statement = db.prepare(sql)
  toc.each do |entry|
    statement.execute([entry[:name], entry[:type], entry[:path]])
  end
end

def add_icon
  FileUtils.cp("assets/nix-darwin.icon.png", File.join(TMP_DIR_DOCSET, "icon.png"))
  FileUtils.cp("assets/nix-darwin.icon@2x.png", File.join(TMP_DIR_DOCSET, "icon@2x.png"))
end

def build
  cleanup
  setup

  fetch_source

  write_plist(id: "nix-darwin", name: "nix-darwin", url: DOC_URL)
  db = setup_db

  copy_files
  add_icon

  Dir.glob(File.join(TMP_DIR_DOCSET_DOCUMENTS, "/**/*.html")) do |file|
    html = parse_html(file)
    toc, new_html = process_html(html)
    populate_db(db, toc)
    write_html(new_html, file)
  end
end

build
