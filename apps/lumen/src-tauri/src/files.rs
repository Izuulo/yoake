//! Turns an attached file into plain text for the answer model: text and code as
//! they are, PDFs, Word, PowerPoint, OpenDocument, EPUB and spreadsheets by format.

use serde::Serialize;
use std::io::{Cursor, Read};

/// Largest file read, in bytes.
pub const MAX_BYTES: usize = 25 * 1024 * 1024;
/// Most text kept from one file, in characters.
pub const MAX_CHARS: usize = 60_000;

#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct Extracted {
    pub name: String,
    pub text: String,
    /// The file had more text than `MAX_CHARS`; the rest was left out.
    pub truncated: bool,
}

/// Reads `bytes` as the kind of file `name` says it is.
pub fn extract(name: &str, bytes: &[u8]) -> Result<Extracted, String> {
    if bytes.len() > MAX_BYTES {
        return Err(format!("{name} is over {} MB", MAX_BYTES / 1024 / 1024));
    }
    let ext = name
        .rsplit_once('.')
        .map(|(_, e)| e.to_ascii_lowercase())
        .unwrap_or_default();
    let text = match ext.as_str() {
        "pdf" => pdf(bytes)?,
        "docx" | "docm" | "dotx" => {
            zipped_xml(bytes, |p| p == "word/document.xml", &["w:p", "w:tr"])?
        }
        "pptx" | "pptm" => zipped_xml(
            bytes,
            |p| p.starts_with("ppt/slides/slide") && p.ends_with(".xml"),
            &["a:p"],
        )?,
        "odt" | "odp" | "ods" => zipped_xml(
            bytes,
            |p| p == "content.xml",
            &["text:p", "text:h", "table:table-row"],
        )?,
        "epub" => zipped_xml(
            bytes,
            |p| p.ends_with(".xhtml") || p.ends_with(".html") || p.ends_with(".htm"),
            HTML_BLOCKS,
        )?,
        "xlsx" | "xlsm" | "xls" | "xlsb" => sheets(bytes)?,
        "html" | "htm" | "xhtml" => markup_text(&utf8(bytes), HTML_BLOCKS),
        "rtf" => rtf_text(&utf8(bytes)),
        "xml" => {
            let src = utf8(bytes);
            xml_records(&src).unwrap_or_else(|| markup_text(&src, &[]))
        }
        "png" | "jpg" | "jpeg" | "gif" | "webp" | "bmp" | "heic" | "avif" | "tiff" | "svgz" => {
            return Err(format!("{name}: images can't be read yet"))
        }
        "zip" | "gz" | "tar" | "7z" | "rar" | "xz" | "bz2" | "zst" => {
            return Err(format!(
                "{name}: archives can't be read; attach the files inside"
            ))
        }
        "doc" | "ppt" => {
            return Err(format!(
                "{name}: old Office files can't be read; save it as .{ext}x"
            ))
        }
        _ => plain(name, bytes)?,
    };
    let text = tidy(&text);
    if text.trim().is_empty() {
        return Err(format!("{name} has no text Lumen can read"));
    }
    let truncated = text.chars().count() > MAX_CHARS;
    let text = if truncated {
        text.chars().take(MAX_CHARS).collect()
    } else {
        text
    };
    Ok(Extracted {
        name: name.to_string(),
        text,
        truncated,
    })
}

const HTML_BLOCKS: &[&str] = &[
    "p",
    "div",
    "br",
    "li",
    "tr",
    "h1",
    "h2",
    "h3",
    "h4",
    "h5",
    "h6",
    "section",
    "article",
    "blockquote",
    "pre",
    "table",
    "ul",
    "ol",
];

fn utf8(bytes: &[u8]) -> String {
    String::from_utf8_lossy(bytes.strip_prefix(b"\xEF\xBB\xBF").unwrap_or(bytes)).into_owned()
}

/// Text, code, CSV, JSON and anything else that is really text; binary files are refused.
fn plain(name: &str, bytes: &[u8]) -> Result<String, String> {
    let head = &bytes[..bytes.len().min(8192)];
    if head.contains(&0) {
        // UTF-16 text has a byte-order mark; other files with zero bytes are binary.
        if let Some(text) = utf16(bytes) {
            return Ok(text);
        }
        return Err(format!("{name} isn't a kind of file Lumen can read"));
    }
    Ok(utf8(bytes))
}

fn utf16(bytes: &[u8]) -> Option<String> {
    let (le, rest) = match bytes {
        [0xFF, 0xFE, rest @ ..] => (true, rest),
        [0xFE, 0xFF, rest @ ..] => (false, rest),
        _ => return None,
    };
    let units: Vec<u16> = rest
        .chunks_exact(2)
        .map(|c| {
            if le {
                u16::from_le_bytes([c[0], c[1]])
            } else {
                u16::from_be_bytes([c[0], c[1]])
            }
        })
        .collect();
    Some(String::from_utf16_lossy(&units))
}

fn pdf(bytes: &[u8]) -> Result<String, String> {
    // The PDF library can panic on odd files; treat that as unreadable.
    let bytes = bytes.to_vec();
    std::panic::catch_unwind(move || pdf_extract::extract_text_from_mem(&bytes))
        .map_err(|_| "This PDF couldn't be read".to_string())?
        .map_err(|e| format!("This PDF couldn't be read: {e}"))
}

/// The text of the XML parts matching `want` inside a zip, in name order
/// (so slide2 comes before slide10).
fn zipped_xml(
    bytes: &[u8],
    want: impl Fn(&str) -> bool,
    blocks: &[&str],
) -> Result<String, String> {
    let mut archive = zip::ZipArchive::new(Cursor::new(bytes))
        .map_err(|e| format!("Couldn't open the file: {e}"))?;
    let mut names: Vec<String> = archive
        .file_names()
        .filter_map(Result::ok)
        .filter(|n| want(n))
        .map(|n| n.into_owned())
        .collect();
    names.sort_by_key(|n| natural_key(n));
    let mut out = String::new();
    for n in names {
        let mut xml = String::new();
        if let Ok(mut f) = archive.by_name(&n) {
            if f.read_to_string(&mut xml).is_ok() {
                out.push_str(&markup_text(&xml, blocks));
                out.push_str("\n\n");
            }
        }
    }
    Ok(out)
}

/// "slide10.xml" sorts after "slide2.xml".
fn natural_key(name: &str) -> (String, u64) {
    let digits: String = name.chars().filter(char::is_ascii_digit).collect();
    let stem: String = name.chars().filter(|c| !c.is_ascii_digit()).collect();
    (stem, digits.parse().unwrap_or(0))
}

fn sheets(bytes: &[u8]) -> Result<String, String> {
    use calamine::{open_workbook_auto_from_rs, Data, Reader};
    let mut book = open_workbook_auto_from_rs(Cursor::new(bytes.to_vec()))
        .map_err(|e| format!("Couldn't open the sheet: {e}"))?;
    let mut out = String::new();
    for name in book.sheet_names().to_owned() {
        let Ok(range) = book.worksheet_range(&name) else {
            continue;
        };
        out.push_str(&format!("## {name}\n"));
        for row in range.rows() {
            let cells: Vec<String> = row
                .iter()
                .map(|c| match c {
                    Data::Empty => String::new(),
                    other => other.to_string().replace(['\t', '\n'], " "),
                })
                .collect();
            if cells.iter().any(|c| !c.is_empty()) {
                out.push_str(&cells.join("\t"));
                out.push('\n');
            }
        }
        out.push('\n');
    }
    Ok(out)
}

/// One element of a parsed XML file.
#[derive(Default)]
struct Node {
    name: String,
    text: String,
    children: Vec<Node>,
}

impl Node {
    fn is_leaf(&self) -> bool {
        self.children.is_empty()
    }
    /// An element of only leaf elements, like one entry in an export.
    fn is_record(&self) -> bool {
        !self.children.is_empty() && self.children.iter().all(Node::is_leaf)
    }
}

/// Data-style XML (exports, feeds, configs) as compact text: runs of alike
/// records become one table with a header row instead of repeating every tag,
/// and empty fields are left out. `None` when the XML doesn't parse.
pub fn xml_records(src: &str) -> Option<String> {
    let root = parse_xml(src)?;
    let mut out = String::new();
    render_node(&root, &mut out);
    Some(out)
}

fn parse_xml(src: &str) -> Option<Node> {
    let mut stack = vec![Node::default()];
    let mut rest = src;
    while !rest.is_empty() {
        let Some(open) = rest.find('<') else {
            stack.last_mut()?.text.push_str(&decode(rest));
            break;
        };
        stack.last_mut()?.text.push_str(&decode(&rest[..open]));
        rest = &rest[open..];
        if let Some(r) = rest.strip_prefix("<![CDATA[") {
            let end = r.find("]]>")?;
            stack.last_mut()?.text.push_str(&r[..end]);
            rest = &r[end + 3..];
        } else if let Some(r) = rest.strip_prefix("<!--") {
            rest = &r[r.find("-->")? + 3..];
        } else if rest.starts_with("<?") || rest.starts_with("<!") {
            rest = &rest[rest.find('>')? + 1..];
        } else {
            let close = rest.find('>')?;
            let tag = &rest[1..close];
            rest = &rest[close + 1..];
            if tag.starts_with('/') {
                let node = stack.pop()?;
                stack.last_mut()?.children.push(node);
            } else {
                let name = tag
                    .split(|c: char| c.is_whitespace() || c == '/')
                    .next()
                    .unwrap_or("")
                    .to_string();
                let node = Node {
                    name,
                    ..Node::default()
                };
                if tag.ends_with('/') {
                    stack.last_mut()?.children.push(node);
                } else {
                    stack.push(node);
                }
            }
        }
    }
    if stack.len() != 1 {
        return None;
    }
    stack.pop()
}

fn cell(s: &str) -> String {
    s.split_whitespace().collect::<Vec<_>>().join(" ")
}

fn render_node(node: &Node, out: &mut String) {
    let text = cell(&node.text);
    if !text.is_empty() {
        out.push_str(&text);
        out.push('\n');
    }
    let kids = &node.children;
    let mut i = 0;
    while i < kids.len() {
        let k = &kids[i];
        if k.is_leaf() {
            let v = cell(&k.text);
            if !v.is_empty() {
                out.push_str(&format!("{}: {v}\n", k.name));
            }
            i += 1;
        } else if k.is_record() {
            let run = kids[i..]
                .iter()
                .take_while(|n| n.name == k.name && n.is_record())
                .count();
            render_records(&kids[i..i + run], out);
            i += run;
        } else {
            out.push_str(&format!("\n{}\n", k.name));
            render_node(k, out);
            i += 1;
        }
    }
}

/// Alike records as one table: a header of field names, then a row each.
fn render_records(records: &[Node], out: &mut String) {
    let mut fields: Vec<&str> = Vec::new();
    for r in records {
        for c in &r.children {
            if !fields.contains(&c.name.as_str()) && !cell(&c.text).is_empty() {
                fields.push(&c.name);
            }
        }
    }
    let name = &records[0].name;
    if records.len() == 1 {
        out.push_str(&format!("\n{name}\n"));
        for c in &records[0].children {
            let v = cell(&c.text);
            if !v.is_empty() {
                out.push_str(&format!("{}: {v}\n", c.name));
            }
        }
        return;
    }
    out.push_str(&format!(
        "\n{name} ({} rows)\n{}\n",
        records.len(),
        fields.join("\t")
    ));
    for r in records {
        let row: Vec<String> = fields
            .iter()
            .map(|f| {
                r.children
                    .iter()
                    .find(|c| c.name == *f)
                    .map(|c| cell(&c.text))
                    .unwrap_or_default()
            })
            .collect();
        out.push_str(&row.join("\t"));
        out.push('\n');
    }
}

/// Strips tags from XML or HTML, breaking lines at `blocks` and decoding entities.
/// Script and style contents are dropped.
pub fn markup_text(src: &str, blocks: &[&str]) -> String {
    let mut out = String::with_capacity(src.len() / 2);
    let mut rest = src;
    while let Some(open) = rest.find('<') {
        out.push_str(&decode(&rest[..open]));
        let after = &rest[open + 1..];
        let Some(close) = after.find('>') else { break };
        let tag = &after[..close];
        rest = &after[close + 1..];
        let name = tag
            .trim_start_matches('/')
            .split(|c: char| c.is_whitespace() || c == '/')
            .next()
            .unwrap_or("")
            .to_ascii_lowercase();
        if !tag.starts_with('/') && (name == "script" || name == "style") {
            let end = format!("</{name}");
            match rest.to_ascii_lowercase().find(&end) {
                Some(i) => rest = &rest[i..],
                None => break,
            }
            continue;
        }
        if name == "w:tab" || name == "text:tab" {
            out.push('\t');
        } else if blocks.iter().any(|b| b.eq_ignore_ascii_case(&name))
            && (tag.starts_with('/') || tag.ends_with('/') || name == "br")
        {
            out.push('\n');
        }
    }
    out.push_str(&decode(rest.split('<').next().unwrap_or("")));
    out
}

fn decode(s: &str) -> String {
    if !s.contains('&') {
        return s.to_string();
    }
    let mut out = String::with_capacity(s.len());
    let mut rest = s;
    while let Some(i) = rest.find('&') {
        out.push_str(&rest[..i]);
        let after = &rest[i + 1..];
        let end = after.find(';').filter(|&e| e <= 10);
        let decoded = end.and_then(|e| {
            let ent = &after[..e];
            let ch = match ent {
                "amp" => Some('&'),
                "lt" => Some('<'),
                "gt" => Some('>'),
                "quot" => Some('"'),
                "apos" => Some('\''),
                "nbsp" => Some(' '),
                _ if ent.starts_with("#x") || ent.starts_with("#X") => {
                    u32::from_str_radix(&ent[2..], 16)
                        .ok()
                        .and_then(char::from_u32)
                }
                _ if ent.starts_with('#') => ent[1..].parse().ok().and_then(char::from_u32),
                _ => None,
            };
            ch.map(|c| (c, e))
        });
        match decoded {
            Some((c, e)) => {
                out.push(c);
                rest = &after[e + 1..];
            }
            None => {
                out.push('&');
                rest = after;
            }
        }
    }
    out.push_str(rest);
    out
}

/// Plain text from RTF: control words dropped, `\par` as new lines, groups like fonts skipped.
fn rtf_text(src: &str) -> String {
    let mut out = String::new();
    let mut chars = src.chars().peekable();
    // Depth of a skipped group ({\fonttbl …}, {\*\…}), if inside one.
    let mut depth = 0i32;
    let mut skip_at: Option<i32> = None;
    while let Some(c) = chars.next() {
        match c {
            '{' => depth += 1,
            '}' => {
                if skip_at == Some(depth) {
                    skip_at = None;
                }
                depth -= 1;
            }
            '\\' => {
                let mut word = String::new();
                while let Some(&n) = chars.peek() {
                    if n.is_ascii_alphabetic() {
                        word.push(n);
                        chars.next();
                    } else {
                        break;
                    }
                }
                if word.is_empty() {
                    match chars.next() {
                        Some('*') => skip_at = skip_at.or(Some(depth)),
                        Some('\'') => {
                            let hex: String = chars.by_ref().take(2).collect();
                            if skip_at.is_none() {
                                if let Ok(b) = u8::from_str_radix(&hex, 16) {
                                    out.push(b as char);
                                }
                            }
                        }
                        Some(other) if skip_at.is_none() => out.push(other),
                        _ => {}
                    }
                    continue;
                }
                // A numeric parameter, then one optional space.
                while chars
                    .peek()
                    .is_some_and(|n| n.is_ascii_digit() || *n == '-')
                {
                    chars.next();
                }
                if chars.peek() == Some(&' ') {
                    chars.next();
                }
                match word.as_str() {
                    "fonttbl" | "colortbl" | "stylesheet" | "info" | "pict" => {
                        skip_at = skip_at.or(Some(depth))
                    }
                    "par" | "line" if skip_at.is_none() => out.push('\n'),
                    "tab" if skip_at.is_none() => out.push('\t'),
                    _ => {}
                }
            }
            '\r' | '\n' => {}
            _ if skip_at.is_none() && depth > 0 => out.push(c),
            _ => {}
        }
    }
    out
}

/// Trims trailing spaces and squeezes runs of blank lines, so page breaks don't waste room.
fn tidy(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    let mut blank = 0;
    for line in text.replace("\r\n", "\n").replace('\r', "\n").lines() {
        let line = line.trim_end();
        if line.trim().is_empty() {
            blank += 1;
            if blank > 1 {
                continue;
            }
        } else {
            blank = 0;
        }
        out.push_str(line);
        out.push('\n');
    }
    out.trim().to_string()
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;

    fn zip_of(parts: &[(&str, &str)]) -> Vec<u8> {
        let mut buf = Cursor::new(Vec::new());
        let mut w = zip::ZipWriter::new(&mut buf);
        for (name, body) in parts {
            w.start_file(*name, zip::write::SimpleFileOptions::default())
                .unwrap();
            w.write_all(body.as_bytes()).unwrap();
        }
        w.finish().unwrap();
        buf.into_inner()
    }

    #[test]
    fn reads_text_and_code_as_is() {
        let e = extract(
            "main.rs",
            b"\xEF\xBB\xBFfn main() {}\r\n\r\n\r\n\r\n// end  ",
        )
        .unwrap();
        assert_eq!(e.text, "fn main() {}\n\n// end");
        assert!(!e.truncated);
        assert_eq!(
            extract("notes", b"no extension").unwrap().text,
            "no extension"
        );
    }

    #[test]
    fn reads_utf16_and_refuses_binary() {
        let mut le = vec![0xFF, 0xFE];
        for u in "héllo".encode_utf16() {
            le.extend(u.to_le_bytes());
        }
        assert_eq!(extract("a.txt", &le).unwrap().text, "héllo");
        assert!(extract("a.bin", &[1, 0, 2, 0, 3])
            .unwrap_err()
            .contains("isn't a kind of file"));
    }

    #[test]
    fn refuses_images_archives_and_empty_files() {
        assert!(extract("a.png", b"x").unwrap_err().contains("images"));
        assert!(extract("a.zip", b"x").unwrap_err().contains("archives"));
        assert!(extract("a.doc", b"x").unwrap_err().contains(".docx"));
        assert!(extract("a.txt", b"  \n ").unwrap_err().contains("no text"));
        assert!(extract("big.txt", &vec![b'a'; MAX_BYTES + 1])
            .unwrap_err()
            .contains("25 MB"));
    }

    #[test]
    fn cuts_long_files() {
        let e = extract("a.txt", "é".repeat(MAX_CHARS + 5).as_bytes()).unwrap();
        assert!(e.truncated);
        assert_eq!(e.text.chars().count(), MAX_CHARS);
    }

    #[test]
    fn reads_html_without_scripts() {
        let html = "<html><head><style>p{}</style><script>alert(1)</script></head>\
                    <body><h1>Title</h1><p>One &amp; two&#33;</p><br>Three &nope; &#x41;</body></html>";
        assert_eq!(
            extract("a.html", html.as_bytes()).unwrap().text,
            "Title\nOne & two!\n\nThree &nope; A"
        );
    }

    #[test]
    fn reads_docx_paragraphs() {
        let doc = r#"<w:document><w:body><w:p><w:r><w:t>Hello</w:t></w:r><w:r><w:tab/><w:t xml:space="preserve"> world</w:t></w:r></w:p><w:p><w:r><w:t>Second &lt;para&gt;</w:t></w:r></w:p></w:body></w:document>"#;
        let bytes = zip_of(&[
            ("word/document.xml", doc),
            ("word/styles.xml", "<x>junk</x>"),
        ]);
        assert_eq!(
            extract("a.docx", &bytes).unwrap().text,
            "Hello\t world\nSecond <para>"
        );
    }

    #[test]
    fn reads_slides_in_order() {
        let slide = |t: &str| format!("<p:sld><a:p><a:r><a:t>{t}</a:t></a:r></a:p></p:sld>");
        let bytes = zip_of(&[
            ("ppt/slides/slide10.xml", &slide("ten")),
            ("ppt/slides/slide2.xml", &slide("two")),
            ("ppt/slides/_rels/slide2.xml.rels", "<r>nope</r>"),
        ]);
        assert_eq!(extract("deck.pptx", &bytes).unwrap().text, "two\n\nten");
    }

    #[test]
    fn reads_rtf() {
        let rtf = r"{\rtf1\ansi{\fonttbl{\f0 Arial;}}{\*\generator Word;}\f0 Hello\par Caf\'e9 {\b bold}\tab end}";
        assert_eq!(
            extract("a.rtf", rtf.as_bytes()).unwrap().text,
            "Hello\nCafé bold\tend"
        );
    }

    #[test]
    fn bad_office_and_pdf_files_fail_cleanly() {
        assert!(extract("a.docx", b"not a zip").is_err());
        assert!(extract("a.pdf", b"%PDF-1.4 garbage").is_err());
        assert!(extract("a.xlsx", b"nope").is_err());
    }

    #[test]
    fn xml_exports_become_tables() {
        let src = r#"<?xml version="1.0"?>
<list><!-- note --><info><user>izu</user><total>2</total></info>
<anime><id>1</id><title><![CDATA[[Oshi no Ko]]]></title><score>9</score><notes></notes></anime>
<anime><id>2</id><title>Frieren &amp; co</title><score/><notes></notes></anime>
</list>"#;
        let e = extract("list.xml", src.as_bytes()).unwrap();
        assert!(e.text.contains("user: izu"), "{}", e.text);
        assert!(
            e.text.contains("anime (2 rows)\nid\ttitle\tscore\n"),
            "{}",
            e.text
        );
        assert!(
            e.text.contains("1\t[Oshi no Ko]\t9\n2\tFrieren & co"),
            "{}",
            e.text
        );
        assert!(!e.text.contains("notes"));
    }

    #[test]
    fn broken_xml_still_reads() {
        let e = extract("bad.xml", b"<a><b>hello</b>").unwrap();
        assert!(e.text.contains("hello"));
    }
}
