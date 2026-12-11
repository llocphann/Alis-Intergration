use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HeadingItem {
    pub level: usize,
    pub text: String,
    pub line: usize,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BlockItem {
    pub id: usize,
    pub kind: String,
    pub level: usize,
    pub indent: usize,
    pub line_start: usize,
    pub line_end: usize,
    pub fold_end_line: usize,
    pub foldable: bool,
    pub todo_state: String,
    pub callout_type: String,
    pub title: String,
    pub lang: String,
    pub text: String,
    pub raw_text: String,
    pub rich_html: String,
    pub wikilinks: Vec<String>,
    pub tags: Vec<String>,
    pub table_headers: Vec<String>,
    pub table_rows: Vec<Vec<String>>,
    pub block_id: String,
    pub collapsible: bool,
    pub default_collapsed: bool,
    pub embed_target: String,
    pub embed_subpath: String,
    pub embed_rel_path: String,
    pub embed_title: String,
    pub embed_excerpt: String,
    pub embed_lines: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FlashcardCandidate {
    pub front: String,
    pub back: String,
    pub line: usize,
    pub kind: String,
}


pub fn html_escape(input: &str) -> String {
    let mut out = String::with_capacity(input.len() + 16);
    for ch in input.chars() {
        match ch {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            '\'' => out.push_str("&#39;"),
            _ => out.push(ch),
        }
    }
    out
}

pub fn encode_wikilink_href_target(input: &str) -> String {
    let mut out = String::with_capacity(input.len() + 8);
    for ch in input.chars() {
        match ch {
            '%' => out.push_str("%25"),
            ' ' => out.push_str("%20"),
            '?' => out.push_str("%3F"),
            '#' => out.push_str("%23"),
            '\r' | '\n' | '\t' => {}
            _ => out.push(ch),
        }
    }
    out
}

pub fn is_image_target(path_str: &str) -> bool {
    let lower = path_str.trim().to_ascii_lowercase();
    [".png", ".jpg", ".jpeg", ".webp", ".gif", ".svg", ".bmp", ".ico"]
        .iter()
        .any(|ext| lower.ends_with(ext))
}

pub fn extract_wikilinks_from_line(line: &str) -> Vec<(String, String)> {
    // Returns Vec<(target_note, display_label)>
    let mut out = Vec::new();
    let bytes = line.as_bytes();
    let mut i = 0;
    while i + 3 < bytes.len() {
        if bytes[i] == b'[' && bytes[i + 1] == b'['
            && let Some(end_offset) = line[i + 2..].find("]]") {
                let inner = &line[i + 2..i + 2 + end_offset];
                if !inner.is_empty()
                    && !inner.contains('\n')
                    && !inner.contains('[')
                    && !inner.contains(']')
                {
                    let (target_part, alias_part) = match inner.split_once('|') {
                        Some((t, a)) => (t.trim(), a.trim()),
                        None => (inner.trim(), inner.trim()),
                    };
                    let base_target = match target_part.split_once('#') {
                        Some((b, _)) => b.trim(),
                        None => target_part,
                    };
                    if !base_target.is_empty() && !is_image_target(base_target) {
                        let label = if alias_part.is_empty() { base_target } else { alias_part };
                        out.push((base_target.to_string(), label.to_string()));
                    }
                    i += 4 + end_offset;
                    continue;
                }
            }
        i += 1;
    }
    out
}

pub fn extract_tags_from_line(line: &str) -> Vec<String> {
    let mut out = Vec::new();
    // Strip inline code `...` and markdown link targets `](...)` so anchor links like [Jump](#sec-1) never create tags.
    let raw_chars: Vec<char> = line.chars().collect();
    let mut cleaned = String::with_capacity(line.len());
    let mut in_code = false;
    let mut k = 0usize;
    while k < raw_chars.len() {
        let ch = raw_chars[k];
        if ch == '`' {
            in_code = !in_code;
            k += 1;
        } else if !in_code && ch == ']' && k + 1 < raw_chars.len() && raw_chars[k + 1] == '(' {
            cleaned.push(']');
            k += 2;
            let mut depth = 1usize;
            while k < raw_chars.len() && depth > 0 {
                if raw_chars[k] == '(' {
                    depth += 1;
                } else if raw_chars[k] == ')' {
                    depth -= 1;
                }
                k += 1;
            }
        } else if !in_code {
            cleaned.push(ch);
            k += 1;
        } else {
            k += 1;
        }
    }
    let chars: Vec<char> = cleaned.chars().collect();
    let mut i = 0;
    while i < chars.len() {
        if chars[i] == '#' {
            let prev_ok = i == 0 || chars[i - 1].is_whitespace() || matches!(chars[i - 1], '(' | '[' | ',' | ';');
            if prev_ok && i + 1 < chars.len() {
                let mut j = i + 1;
                while j < chars.len()
                    && (chars[j].is_alphanumeric() || matches!(chars[j], '_' | '-' | '/'))
                {
                    j += 1;
                }
                if j > i + 1 {
                    let candidate: String = chars[i + 1..j].iter().collect::<String>().to_lowercase();
                    // Reject pure hex/numbers like #123456
                    let has_alpha = candidate.chars().any(|c| c.is_alphabetic());
                    if has_alpha {
                        out.push(candidate);
                    }
                    i = j;
                    continue;
                }
            }
        }
        i += 1;
    }
    out
}

pub fn render_inline_rich_html(line: &str) -> String {
    // Converts [[wikilinks]], [[ ]] empty placeholders, [label](url), ![alt](url), <br>, #tags, **bold**, *italic*, _italic_, `code`, ==highlight==, $math$, and \n into styled HTML
    let mut result = String::with_capacity(line.len() * 2);
    let chars: Vec<char> = line.chars().collect();
    let n = chars.len();
    let mut i = 0;
    while i < n {
        // Check <br>, <br/>, <br />
        if chars[i] == '<' && i + 3 < n {
            let rem: String = chars[i.. (i + 7).min(n)].iter().collect();
            let rem_low = rem.to_ascii_lowercase();
            if rem_low.starts_with("<br>") {
                result.push_str("<br/>");
                i += 4;
                continue;
            } else if rem_low.starts_with("<br/>") {
                result.push_str("<br/>");
                i += 5;
                continue;
            } else if rem_low.starts_with("<br />") {
                result.push_str("<br/>");
                i += 6;
                continue;
            }
        }
        // Check ![[embed]]
        if i + 4 < n && chars[i] == '!' && chars[i + 1] == '[' && chars[i + 2] == '[' {
            let mut j = i + 3;
            while j + 1 < n
                && chars[j] != '['
                && chars[j] != ']'
                && chars[j] != '\n'
            {
                j += 1;
            }
            if j + 1 < n && chars[j] == ']' && chars[j + 1] == ']' {
                let inner: String = chars[i + 3..j].iter().collect();
                let (target_part, alias_part) = match inner.split_once('|') {
                    Some((t, a)) => (t.trim(), a.trim()),
                    None => (inner.trim(), inner.trim()),
                };
                if !target_part.contains("Custom_Views/") {
                    let display = if alias_part.is_empty() || alias_part.chars().all(|c| c.is_ascii_digit()) {
                        target_part.rsplit('/').next().unwrap_or(target_part)
                    } else {
                        alias_part
                    };
                    let href_target = encode_wikilink_href_target(target_part);
                    result.push_str(&format!(
                        "<a href=\"wikilink:{}\" style=\"color:#38bdf8;text-decoration:none;\">🖼 {}</a>",
                        html_escape(&href_target),
                        html_escape(display)
                    ));
                }
                i = j + 2;
                continue;
            }
        }
        // Check ![alt](url) external image/media link
        if i + 4 < n && chars[i] == '!' && chars[i + 1] == '[' && chars[i + 2] != '[' {
            let mut j = i + 2;
            while j < n && chars[j] != ']' && chars[j] != '\n' {
                j += 1;
            }
            if j + 2 < n && chars[j] == ']' && chars[j + 1] == '(' {
                let mut k = j + 2;
                while k < n && chars[k] != ')' && chars[k] != '\n' {
                    k += 1;
                }
                if k < n && chars[k] == ')' {
                    let label: String = chars[i + 2..j].iter().collect();
                    let url: String = chars[j + 2..k].iter().collect();
                    let url_t = url.trim();
                    let disp = if label.trim().is_empty() { url_t } else { label.trim() };
                    if !url_t.is_empty() {
                        result.push_str(&format!(
                            "<a href=\"{}\" style=\"color:#7dcfff;text-decoration:underline;\">▶ {}</a>",
                            html_escape(url_t),
                            html_escape(disp)
                        ));
                    }
                    i = k + 1;
                    continue;
                }
            }
        }
        // Check [[wikilink]] or empty [[ ]] placeholder
        if i + 3 < n && chars[i] == '[' && chars[i + 1] == '[' {
            let mut j = i + 2;
            while j + 1 < n
                && chars[j] != '['
                && chars[j] != ']'
                && chars[j] != '\n'
            {
                j += 1;
            }
            if j + 1 < n && chars[j] == ']' && chars[j + 1] == ']' {
                let inner: String = chars[i + 2..j].iter().collect();
                let (target_part, alias_part) = match inner.split_once('|') {
                    Some((t, a)) => (t.trim(), a.trim()),
                    None => (inner.trim(), inner.trim()),
                };
                let base_target = match target_part.split_once('#') {
                    Some((b, _)) => b.trim(),
                    None => target_part,
                };
                let display = if alias_part.is_empty() { base_target } else { alias_part };
                if base_target.is_empty() && display.is_empty() {
                    result.push_str(
                        "<span style=\"background-color:#1e293b;color:#94a3b8;font-style:italic;padding:1px 6px;\">&nbsp;Related note&nbsp;</span>",
                    );
                } else {
                    let href_target = encode_wikilink_href_target(base_target);
                    result.push_str(&format!(
                        "<a href=\"wikilink:{}\" style=\"color:#7dd3fc;text-decoration:none;font-weight:600;\">{}</a>",
                        html_escape(&href_target),
                        html_escape(display)
                    ));
                }
                i = j + 2;
                continue;
            }
        }
        // Check standard markdown link [label](url)
        if chars[i] == '[' && (i + 1 < n && chars[i + 1] != '[') {
            let mut j = i + 1;
            while j < n && chars[j] != ']' && chars[j] != '\n' {
                j += 1;
            }
            if j + 2 < n && chars[j] == ']' && chars[j + 1] == '(' {
                let mut k = j + 2;
                while k < n && chars[k] != ')' && chars[k] != '\n' {
                    k += 1;
                }
                if k < n && chars[k] == ')' {
                    let label: String = chars[i + 1..j].iter().collect();
                    let url: String = chars[j + 2..k].iter().collect();
                    let label_t = label.trim();
                    let url_t = url.trim();
                    if url_t.is_empty() {
                        let placeholder = if label_t.is_empty() { "Source" } else { label_t };
                        result.push_str(&format!(
                            "<span style=\"background-color:#1e293b;color:#94a3b8;font-style:italic;padding:1px 6px;\">&nbsp;{}&nbsp;</span>",
                            html_escape(placeholder)
                        ));
                    } else {
                        result.push_str(&format!(
                            "<a href=\"{}\" style=\"color:#7dcfff;text-decoration:underline;\">{}</a>",
                            html_escape(url_t),
                            html_escape(if label_t.is_empty() { url_t } else { label_t })
                        ));
                    }
                    i = k + 1;
                    continue;
                }
            }
        }
        // Check bare URL https:// or http://
        if (chars[i] == 'h' || chars[i] == 'H') && i + 8 < n {
            let prefix: String = chars[i..(i + 8).min(n)].iter().collect();
            let prefix_low = prefix.to_ascii_lowercase();
            if prefix_low.starts_with("https://") || prefix_low.starts_with("http://") {
                let mut j = i;
                while j < n && !chars[j].is_whitespace() && !matches!(chars[j], ')' | ']' | '>' | '"' | '\'') {
                    j += 1;
                }
                let url_str: String = chars[i..j].iter().collect();
                result.push_str(&format!(
                    "<a href=\"{}\" style=\"color:#7dcfff;text-decoration:underline;\">{}</a>",
                    html_escape(&url_str),
                    html_escape(&url_str)
                ));
                i = j;
                continue;
            }
        }
        // Check `inline code`
        if chars[i] == '`' {
            let mut j = i + 1;
            while j < n && chars[j] != '`' {
                j += 1;
            }
            if j < n {
                let code_str: String = chars[i + 1..j].iter().collect();
                let code_trim = code_str.trim();
                if code_trim.starts_with('[')
                    && code_trim.ends_with(')')
                    && (code_trim.contains("](http://") || code_trim.contains("](https://"))
                {
                    result.push_str(&render_inline_rich_html(code_trim));
                } else {
                    result.push_str(&format!(
                        "<span style=\"font-family:monospace;background-color:#1e293b;color:#f8fafc;padding:1px 4px;\">{}</span>",
                        html_escape(&code_str)
                    ));
                }
                i = j + 1;
                continue;
            }
        }
        // Check ==highlight==
        if i + 3 < n && chars[i] == '=' && chars[i + 1] == '=' {
            let mut j = i + 2;
            while j + 1 < n && !(chars[j] == '=' && chars[j + 1] == '=') {
                j += 1;
            }
            if j + 1 < n {
                let hi_str: String = chars[i + 2..j].iter().collect();
                result.push_str(&format!(
                    "<span style=\"background-color:#422006;color:#fde047;padding:0px 3px;\">{}</span>",
                    html_escape(&hi_str)
                ));
                i = j + 2;
                continue;
            }
        }
        // Check **bold**
        if i + 3 < n && chars[i] == '*' && chars[i + 1] == '*' {
            let mut j = i + 2;
            while j + 1 < n && !(chars[j] == '*' && chars[j + 1] == '*') {
                j += 1;
            }
            if j + 1 < n {
                let bold_str: String = chars[i + 2..j].iter().collect();
                result.push_str(&format!("<b>{}</b>", render_inline_rich_html(&bold_str)));
                i = j + 2;
                continue;
            }
        }
        // Check *italic*
        if chars[i] == '*' && i + 1 < n && chars[i + 1] != '*' && !chars[i + 1].is_whitespace() {
            let mut j = i + 1;
            while j < n && chars[j] != '*' && chars[j] != '\n' {
                j += 1;
            }
            if j < n && j > i + 1 && !chars[j - 1].is_whitespace() {
                let it_str: String = chars[i + 1..j].iter().collect();
                result.push_str(&format!("<i>{}</i>", render_inline_rich_html(&it_str)));
                i = j + 1;
                continue;
            }
        }
        // Check _italic_ (only at word/punctuation boundaries so snake_case and URLs are untouched)
        if chars[i] == '_'
            && i + 1 < n
            && chars[i + 1] != '_'
            && !chars[i + 1].is_whitespace()
            && (i == 0
                || chars[i - 1].is_whitespace()
                || matches!(chars[i - 1], '(' | '[' | '>' | '"' | '\'' | '-' | '–' | '—'))
        {
            let mut j = i + 1;
            while j < n && chars[j] != '_' && chars[j] != '\n' {
                j += 1;
            }
            if j < n
                && j > i + 1
                && !chars[j - 1].is_whitespace()
                && (j + 1 == n
                    || chars[j + 1].is_whitespace()
                    || matches!(chars[j + 1], '.' | ',' | ';' | ':' | '!' | '?' | ')' | ']' | '<' | '"' | '\'' | '-' | '–' | '—'))
            {
                let it_str: String = chars[i + 1..j].iter().collect();
                result.push_str(&format!("<i>{}</i>", render_inline_rich_html(&it_str)));
                i = j + 1;
                continue;
            }
        }
        // Check $math$
        if chars[i] == '$' && i + 1 < n && chars[i + 1] != ' ' {
            let mut j = i + 1;
            while j < n && chars[j] != '$' {
                j += 1;
            }
            if j < n && j > i + 1 {
                let math_str: String = chars[i + 1..j].iter().collect();
                result.push_str(&format!(
                    "<span style=\"font-family:serif;font-style:italic;color:#c084fc;\">∑ {}</span>",
                    html_escape(&math_str)
                ));
                i = j + 1;
                continue;
            }
        }
        // Check #tag
        if chars[i] == '#' {
            let prev_ok = i == 0 || chars[i - 1].is_whitespace();
            if prev_ok && i + 1 < n {
                let mut j = i + 1;
                while j < n && (chars[j].is_alphanumeric() || matches!(chars[j], '_' | '-' | '/')) {
                    j += 1;
                }
                if j > i + 1 {
                    let candidate: String = chars[i + 1..j].iter().collect();
                    if candidate.chars().any(|c| c.is_alphabetic()) {
                        let lower = candidate.to_lowercase();
                        result.push_str(&format!(
                            "<a href=\"tag:{}\" style=\"color:#38bdf8;text-decoration:none;\">#{}</a>",
                            html_escape(&lower),
                            html_escape(&lower)
                        ));
                        i = j;
                        continue;
                    }
                }
            }
        }
        match chars[i] {
            '\n' => result.push_str("<br/>"),
            '\r' => {}
            '&' => result.push_str("&amp;"),
            '<' => result.push_str("&lt;"),
            '>' => result.push_str("&gt;"),
            '"' => result.push_str("&quot;"),
            '\'' => result.push_str("&#39;"),
            ch => result.push(ch),
        }
        i += 1;
    }
    result
}

pub fn render_markdown_block_rich_html(raw: &str) -> String {
    let trimmed_all = raw.trim();
    if trimmed_all.is_empty() {
        return String::new();
    }
    let mut out = String::with_capacity(trimmed_all.len() * 2);
    let mut prev_blank = true;
    let raw_lines: Vec<&str> = trimmed_all.lines().collect();
    let mut idx = 0;
    while idx < raw_lines.len() {
        let raw_line = raw_lines[idx];
        let indent_spaces = raw_line
            .chars()
            .take_while(|c| *c == ' ' || *c == '\t')
            .fold(0usize, |acc, c| acc + if c == '\t' { 4 } else { 1 });
        let indent_html = "&nbsp;&nbsp;".repeat((indent_spaces / 2).min(6));
        let t = raw_line.trim();
        if t.is_empty() {
            if !prev_blank {
                out.push_str("<div style=\"margin-top:4px;margin-bottom:4px;\">&nbsp;</div>");
                prev_blank = true;
            }
            idx += 1;
            continue;
        }
        if t.starts_with("![[") && t.contains("Custom_Views/") {
            idx += 1;
            continue;
        }
        prev_blank = false;

        // Markdown table block (| col1 | col2 |)
        if t.starts_with('|') && t.ends_with('|') && t.len() > 2 {
            let mut table_rows: Vec<&str> = Vec::new();
            while idx < raw_lines.len() {
                let row_t = raw_lines[idx].trim();
                if row_t.starts_with('|') && row_t.ends_with('|') && row_t.len() > 2 {
                    table_rows.push(row_t);
                    idx += 1;
                } else {
                    break;
                }
            }
            if !table_rows.is_empty() {
                out.push_str("<table width=\"100%\" cellspacing=\"0\" cellpadding=\"6\" style=\"border-collapse:collapse;margin-top:6px;margin-bottom:6px;border:1px solid #334155;\">");
                let mut is_header = true;
                for row in table_rows {
                    let inner = &row[1..row.len() - 1];
                    let cells: Vec<&str> = inner.split('|').map(|c| c.trim()).collect();
                    let is_sep = cells.iter().all(|c| {
                        !c.is_empty() && c.chars().all(|ch| ch == '-' || ch == ':' || ch == ' ')
                    });
                    if is_sep {
                        is_header = false;
                        continue;
                    }
                    out.push_str("<tr>");
                    for cell in cells {
                        if is_header {
                            out.push_str(&format!(
                                "<th align=\"left\" style=\"background-color:#1e293b;color:#7dcfff;font-weight:700;padding:6px 8px;border:1px solid #334155;\">{}</th>",
                                render_inline_rich_html(cell)
                            ));
                        } else {
                            out.push_str(&format!(
                                "<td style=\"color:#e2e8f0;padding:5px 8px;border:1px solid #1e293b;\">{}</td>",
                                render_inline_rich_html(cell)
                            ));
                        }
                    }
                    out.push_str("</tr>");
                    is_header = false;
                }
                out.push_str("</table>");
                continue;
            }
        }

        // Horizontal rule (Qt RichText ignores CSS color on <hr/>; emit a 1px themed rule table
        // whose #334155 sentinel is re-themed dynamically by Nexus themeRichHtml)
        if t == "---" || t == "***" || t == "___" {
            out.push_str("<table width=\"100%\" cellspacing=\"0\" cellpadding=\"0\" style=\"margin-top:8px;margin-bottom:8px;\"><tr><td height=\"1\" style=\"background-color:#334155;font-size:1px;line-height:1px;\"></td></tr></table>");
            idx += 1;
            continue;
        }

        // Heading (# .. ######)
        let hashes = t.chars().take_while(|c| *c == '#').count();
        if (1..=6).contains(&hashes) && (t.len() == hashes || t[hashes..].starts_with(' ')) {
            let h_title = t[hashes..].trim();
            if !h_title.is_empty() {
                let (pt_size, top_m) = match hashes {
                    1 => ("14pt", "8px"),
                    2 => ("12pt", "6px"),
                    3 => ("11pt", "5px"),
                    _ => ("10pt", "4px"),
                };
                out.push_str(&format!(
                    "<div style=\"margin-top:{};margin-bottom:3px;\"><span style=\"color:#38bdf8;font-weight:700;font-size:{};\">{}</span ></div>",
                    top_m,
                    pt_size,
                    render_inline_rich_html(h_title)
                ));
            }
            idx += 1;
            continue;
        }

        // Blockquote / Callout line (> ...)
        if let Some(after_gt) = t.strip_prefix('>') {
            let q_trim = after_gt.trim();
            if q_trim.starts_with("[!multi-column") || q_trim.starts_with("[!blank") {
                idx += 1;
                continue;
            }
            if let Some(close_idx) = q_trim.strip_prefix("[!").and_then(|s| s.find(']')) {
                let rest_title = q_trim[2 + close_idx + 1..].trim();
                if !rest_title.is_empty() {
                    out.push_str(&format!(
                        "<div style=\"margin-top:4px;margin-bottom:2px;\"><span style=\"color:#38bdf8;font-weight:700;\">▎ {}</span></div>",
                        render_inline_rich_html(rest_title)
                    ));
                }
                idx += 1;
                continue;
            }
            if !q_trim.is_empty() {
                out.push_str(&format!(
                    "<div style=\"margin-top:2px;margin-bottom:2px;margin-left:6px;\"><span style=\"color:#38bdf8;font-weight:700;\">▎</span>&nbsp;{}</div>",
                    render_inline_rich_html(q_trim)
                ));
            }
            idx += 1;
            continue;
        }

        // Task list item (- [ ] / - [x])
        if let Some(task_body) = t
            .strip_prefix("- [ ] ")
            .or_else(|| t.strip_prefix("* [ ] "))
            .or_else(|| (t == "- [ ]" || t == "* [ ]").then_some(""))
        {
            out.push_str(&format!(
                "<div style=\"margin-top:2px;margin-bottom:2px;\">{}<span style=\"color:#38bdf8;font-family:monospace;font-weight:700;\">☐</span>&nbsp;&nbsp;{}</div>",
                indent_html,
                render_inline_rich_html(task_body.trim())
            ));
            idx += 1;
            continue;
        }
        if let Some(done_body) = t
            .strip_prefix("- [x] ")
            .or_else(|| t.strip_prefix("- [X] "))
            .or_else(|| t.strip_prefix("* [x] "))
            .or_else(|| t.strip_prefix("* [X] "))
            .or_else(|| (t == "- [x]" || t == "- [X]").then_some(""))
        {
            out.push_str(&format!(
                "<div style=\"margin-top:2px;margin-bottom:2px;\">{}<span style=\"color:#a6e3a1;font-family:monospace;font-weight:700;\">☑</span>&nbsp;&nbsp;<span style=\"color:#94a3b8;text-decoration:line-through;\">{}</span></div>",
                indent_html,
                render_inline_rich_html(done_body.trim())
            ));
            idx += 1;
            continue;
        }

        // Bullet list item (- / * / +) including bare "-" template bullets
        if let Some(bullet_body) = t
            .strip_prefix("- ")
            .or_else(|| t.strip_prefix("* "))
            .or_else(|| t.strip_prefix("+ "))
            .or_else(|| (t == "-" || t == "*" || t == "+").then_some(""))
        {
            out.push_str(&format!(
                "<div style=\"margin-top:2px;margin-bottom:2px;\">{}<span style=\"color:#38bdf8;font-weight:700;\">•</span>&nbsp;&nbsp;{}</div>",
                indent_html,
                render_inline_rich_html(bullet_body.trim())
            ));
            idx += 1;
            continue;
        }

        // Numbered list item (1. / 1))
        let digit_len = t.chars().take_while(|c| c.is_ascii_digit()).count();
        if digit_len > 0 && (t[digit_len..].starts_with(". ") || t[digit_len..].starts_with(") ")) {
            let num_prefix = &t[..digit_len + 1];
            let num_body = t[digit_len + 2..].trim();
            out.push_str(&format!(
                "<div style=\"margin-top:2px;margin-bottom:2px;\">{}<span style=\"color:#38bdf8;font-family:monospace;font-weight:700;\">{}</span>&nbsp;&nbsp;{}</div>",
                indent_html,
                html_escape(num_prefix),
                render_inline_rich_html(num_body)
            ));
            idx += 1;
            continue;
        }

        // Standard paragraph line
        out.push_str(&format!(
            "<div style=\"margin-top:2px;margin-bottom:2px;\">{}{}</div>",
            indent_html,
            render_inline_rich_html(t)
        ));
        idx += 1;
    }
    out
}

pub fn parse_frontmatter(lines: &[String]) -> (BTreeMap<String, String>, Vec<String>, Vec<String>, usize) {
    let mut props = BTreeMap::new();
    let mut tags = Vec::new();
    let mut aliases = Vec::new();
    if lines.is_empty() || lines[0].trim() != "---" {
        return (props, tags, aliases, 0);
    }
    let mut end_idx = None;
    for (idx, line) in lines.iter().enumerate().skip(1) {
        let trimmed = line.trim();
        if trimmed == "---" || trimmed == "..." {
            end_idx = Some(idx);
            break;
        }
    }
    let Some(end) = end_idx else {
        return (props, tags, aliases, 0);
    };
    let mut current_list_key = String::new();
    for line in &lines[1..end] {
        let trimmed = line.trim();
        if trimmed.is_empty() || trimmed.starts_with('#') {
            continue;
        }
        let indent = line.len() - line.trim_start().len();
        if let Some(rest) = trimmed.strip_prefix("- ").or_else(|| (trimmed == "-").then_some("")) {
            let item = rest.trim().trim_matches('"').trim_matches('\'').to_string();
            if !item.is_empty() && !current_list_key.is_empty() {
                let existing = props.entry(current_list_key.clone()).or_default();
                if existing.is_empty() {
                    *existing = item.clone();
                } else {
                    existing.push_str(", ");
                    existing.push_str(&item);
                }
                if current_list_key == "tags" || current_list_key == "tag" {
                    let clean_tag = item.trim_start_matches('#').to_lowercase();
                    if !clean_tag.is_empty() && !tags.contains(&clean_tag) {
                        tags.push(clean_tag);
                    }
                } else if (current_list_key == "aliases" || current_list_key == "alias")
                    && !aliases.contains(&item) {
                        aliases.push(item);
                    }
            }
            continue;
        }
        if indent > 0 {
            // Skip indented nested YAML mapping keys/continuations so they never overwrite top-level keys.
            if trimmed.contains(':') {
                current_list_key.clear();
            }
            continue;
        }
        if let Some((k, v)) = trimmed.split_once(':') {
            let key = k.trim().to_ascii_lowercase();
            let val = v.trim();
            current_list_key = key.clone();
            if val.starts_with('[') && val.ends_with(']') {
                let inner = &val[1..val.len() - 1];
                let items: Vec<String> = inner
                    .split(',')
                    .map(|s| s.trim().trim_matches('"').trim_matches('\'').to_string())
                    .filter(|s| !s.is_empty())
                    .collect();
                props.insert(key.clone(), items.join(", "));
                if key == "tags" || key == "tag" {
                    for it in items {
                        let clean = it.trim_start_matches('#').to_lowercase();
                        if !clean.is_empty() && !tags.contains(&clean) {
                            tags.push(clean);
                        }
                    }
                } else if key == "aliases" || key == "alias" {
                    for it in items {
                        if !aliases.contains(&it) {
                            aliases.push(it);
                        }
                    }
                }
            } else if !val.is_empty() {
                let clean_val = val.trim_matches('"').trim_matches('\'').to_string();
                props.insert(key.clone(), clean_val.clone());
                if key == "tags" || key == "tag" {
                    for part in clean_val.split(|c: char| c == ',' || c.is_whitespace()) {
                        let clean = part.trim().trim_start_matches('#').to_lowercase();
                        if !clean.is_empty() && !tags.contains(&clean) {
                            tags.push(clean);
                        }
                    }
                } else if (key == "aliases" || key == "alias")
                    && !aliases.contains(&clean_val) {
                        aliases.push(clean_val);
                    }
            }
        }
    }
    (props, tags, aliases, end + 1)
}

/// Zero-allocation task state classifier matching `parse_list_or_task_line`
/// exactly (bullets, numbered lists, and top-level Logseq keywords).
pub fn parse_task_state_str(line: &str) -> Option<&'static str> {
    let trimmed = line.trim_start();
    let bullet_rest = trimmed
        .strip_prefix("- ")
        .or_else(|| trimmed.strip_prefix("* "))
        .or_else(|| trimmed.strip_prefix("+ "))
        .or_else(|| {
            let digits = trimmed.bytes().take_while(|b| b.is_ascii_digit()).count();
            if digits > 0 && trimmed.as_bytes().get(digits..digits + 2) == Some(b". ") {
                Some(&trimmed[digits + 2..])
            } else {
                None
            }
        });
    if let Some(rest) = bullet_rest {
        if rest.starts_with("[ ] ") {
            return Some("TODO");
        }
        if rest.starts_with("[x] ") || rest.starts_with("[X] ") {
            return Some("DONE");
        }
        if rest.starts_with("[-] ") || rest.starts_with("[/] ") {
            return Some("DOING");
        }
        for (kw, state) in [
            ("TODO ", "TODO"),
            ("DONE ", "DONE"),
            ("DOING ", "DOING"),
            ("LATER ", "LATER"),
            ("NOW ", "NOW"),
        ] {
            if rest.starts_with(kw) {
                return Some(state);
            }
        }
        return None;
    }
    for (kw, state) in [
        ("TODO ", "TODO"),
        ("DONE ", "DONE"),
        ("DOING ", "DOING"),
        ("LATER ", "LATER"),
        ("NOW ", "NOW"),
    ] {
        if trimmed.starts_with(kw) {
            return Some(state);
        }
    }
    None
}

pub fn parse_list_or_task_line(line: &str) -> Option<(usize, String, String)> {
    // Returns Some((indent_spaces, todo_state, text_body))
    let indent_spaces = line.chars().take_while(|c| *c == ' ' || *c == '\t').fold(0usize, |acc, c| {
        acc + if c == '\t' { 4 } else { 1 }
    });
    let trimmed = line.trim_start();
    let bullet_rest = trimmed
        .strip_prefix("- ")
        .or_else(|| trimmed.strip_prefix("* "))
        .or_else(|| trimmed.strip_prefix("+ "))
        .or_else(|| {
            let digits = trimmed.chars().take_while(|c| c.is_ascii_digit()).count();
            if digits > 0 && trimmed[digits..].starts_with(". ") {
                Some(&trimmed[digits + 2..])
            } else {
                None
            }
        });
    if let Some(rest) = bullet_rest {
        if let Some(after) = rest.strip_prefix("[ ] ") {
            return Some((indent_spaces / 2, "TODO".to_string(), after.to_string()));
        }
        if let Some(after) = rest.strip_prefix("[x] ").or_else(|| rest.strip_prefix("[X] ")) {
            return Some((indent_spaces / 2, "DONE".to_string(), after.to_string()));
        }
        if let Some(after) = rest.strip_prefix("[-] ").or_else(|| rest.strip_prefix("[/] ")) {
            return Some((indent_spaces / 2, "DOING".to_string(), after.to_string()));
        }
        for kw in ["TODO ", "DONE ", "DOING ", "LATER ", "NOW "] {
            if let Some(after) = rest.strip_prefix(kw) {
                return Some((indent_spaces / 2, kw.trim().to_string(), after.to_string()));
            }
        }
        return Some((indent_spaces / 2, String::new(), rest.to_string()));
    }
    // Logseq top-level TODO / DONE without bullet
    for kw in ["TODO ", "DONE ", "DOING ", "LATER ", "NOW "] {
        if let Some(after) = trimmed.strip_prefix(kw) {
            return Some((indent_spaces / 2, kw.trim().to_string(), after.to_string()));
        }
    }
    None
}

pub fn split_trailing_block_id(raw: &str) -> (String, String) {
    let trimmed = raw.trim_end();
    if let Some(pos) = trimmed.rfind(" ^") {
        let candidate = &trimmed[pos + 2..];
        if candidate.len() >= 2
            && candidate.len() <= 64
            && candidate.chars().all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
        {
            return (trimmed[..pos].trim_end().to_string(), candidate.to_string());
        }
    }
    (trimmed.to_string(), String::new())
}

pub fn parse_blocks(
    lines: &[String],
    body_start: usize,
) -> (Vec<BlockItem>, Vec<HeadingItem>, Vec<FlashcardCandidate>, usize, usize) {
    let mut blocks: Vec<BlockItem> = Vec::new();
    let mut outline: Vec<HeadingItem> = Vec::new();
    let mut flashcards: Vec<FlashcardCandidate> = Vec::new();
    let mut open_tasks = 0usize;
    let mut done_tasks = 0usize;

    let mut i = body_start;
    let n = lines.len();
    while i < n {
        let line = &lines[i];
        let trimmed = line.trim();
        let line_1based = i + 1;

        if trimmed.is_empty() {
            i += 1;
            continue;
        }

        // Check flashcard inline pattern: `front :: back`
        if let Some((left, right)) = trimmed.split_once(" :: ") {
            let front = left.trim_start_matches("- ").trim().to_string();
            let back = right.trim().to_string();
            if !front.is_empty() && !back.is_empty() {
                flashcards.push(FlashcardCandidate {
                    front,
                    back,
                    line: line_1based,
                    kind: "basic".to_string(),
                });
            }
        } else if trimmed.contains("{{c1::") {
            flashcards.push(FlashcardCandidate {
                front: trimmed.trim_start_matches("- ").to_string(),
                back: String::new(),
                line: line_1based,
                kind: "cloze".to_string(),
            });
        }

        // 1. Code fence ```
        if let Some(fence_lang) = trimmed.strip_prefix("```") {
            let lang = fence_lang.trim().to_string();
            let mut j = i + 1;
            let mut code_lines = Vec::new();
            while j < n && !lines[j].trim().starts_with("```") {
                code_lines.push(lines[j].clone());
                j += 1;
            }
            let end_line = if j < n { j + 1 } else { n };
            let body = code_lines.join("\n");
            let is_dataview_widget = (lang.eq_ignore_ascii_case("dataviewjs") || lang.eq_ignore_ascii_case("dataview"))
                && (body.contains("dv.view(")
                    || body.contains("dv.current()")
                    || body.contains("obsidian-HTML-Widgets"));
            if !is_dataview_widget {
                let id = blocks.len();
                blocks.push(BlockItem {
                    id,
                    kind: "code".to_string(),
                    line_start: line_1based,
                    line_end: end_line,
                    fold_end_line: end_line,
                    foldable: code_lines.len() > 1,
                    title: if lang.is_empty() { "code".to_string() } else { lang.clone() },
                    lang,
                    text: body.clone(),
                    raw_text: lines[i..end_line].join("\n"),
                    rich_html: html_escape(&body),
                    ..Default::default()
                });
            }
            i = if j < n { j + 1 } else { n };
            continue;
        }

        // 2. Math block $$
        if trimmed.starts_with("$$") {
            let mut j = i;
            let mut math_lines = Vec::new();
            if trimmed.len() >= 4 && trimmed.ends_with("$$") {
                let inner = trimmed[2..trimmed.len() - 2].trim().to_string();
                math_lines.push(inner);
            } else {
                if let Some(rest) = trimmed.strip_prefix("$$")
                    && !rest.is_empty()
                {
                    math_lines.push(rest.to_string());
                }
                j += 1;
                while j < n && !lines[j].trim().ends_with("$$") {
                    math_lines.push(lines[j].clone());
                    j += 1;
                }
                if j < n {
                    let last = lines[j].trim().trim_end_matches("$$").trim();
                    if !last.is_empty() {
                        math_lines.push(last.to_string());
                    }
                }
            }
            let end_line = (j + 1).min(n);
            let body = math_lines.join("\n");
            let id = blocks.len();
            blocks.push(BlockItem {
                id,
                kind: "math".to_string(),
                line_start: line_1based,
                line_end: end_line,
                fold_end_line: end_line,
                title: "LaTeX".to_string(),
                lang: "latex".to_string(),
                text: body.clone(),
                raw_text: lines[i..end_line].join("\n"),
                rich_html: html_escape(&body),
                ..Default::default()
            });
            i = end_line;
            continue;
        }

        // 2B. HTML <details><summary>Toggle</summary> ... </details>
        if trimmed.to_ascii_lowercase().starts_with("<details") {
            let default_collapsed = !trimmed.to_ascii_lowercase().contains("open");
            let mut j = i + 1;
            let mut title = String::from("Toggle");
            let mut body_lines = Vec::new();
            while j < n {
                let lt = lines[j].trim();
                let lt_low = lt.to_ascii_lowercase();
                if lt_low.starts_with("</details>") {
                    j += 1;
                    break;
                }
                if let Some(s_pos) = lt_low.find("<summary>")
                    && let Some(e_pos) = lt_low.find("</summary>")
                        && e_pos > s_pos + 9 {
                            title = lt[s_pos + 9..e_pos].trim().to_string();
                            let after = lt[e_pos + 10..].trim();
                            if !after.is_empty() {
                                body_lines.push(after.to_string());
                            }
                            j += 1;
                            continue;
                        }
                if !lt.is_empty() {
                    body_lines.push(lt.to_string());
                }
                j += 1;
            }
            let end_line = j.max(i + 1);
            let body = body_lines.join("\n");
            let id = blocks.len();
            blocks.push(BlockItem {
                id,
                kind: "callout".to_string(),
                line_start: line_1based,
                line_end: end_line,
                fold_end_line: end_line,
                foldable: true,
                collapsible: true,
                default_collapsed,
                callout_type: "TOGGLE".to_string(),
                title,
                text: body.clone(),
                raw_text: lines[i..end_line].join("\n"),
                rich_html: render_inline_rich_html(&body),
                ..Default::default()
            });
            i = end_line;
            continue;
        }

        // 3. Callout > [!TYPE] Title
        if trimmed.starts_with("> [!")
            && let Some(close_bracket) = trimmed.find(']')
                && close_bracket >= 4 {
                    let after_bracket = trimmed[close_bracket + 1..].trim_start();
                    let fold_char = after_bracket.chars().next();
                    let collapsible = matches!(fold_char, Some('+') | Some('-'));
                    let default_collapsed = fold_char == Some('-');
                    let rest_after_fold = if collapsible {
                        after_bracket[1..].trim()
                    } else {
                        trimmed[close_bracket + 1..].trim()
                    };
                    let raw_type_inner = trimmed[4..close_bracket].trim();
                    let type_collapsible = raw_type_inner.ends_with('-') || raw_type_inner.ends_with('+');
                    let ctype = raw_type_inner
                        .trim_end_matches('+')
                        .trim_end_matches('-')
                        .to_ascii_uppercase();
                    let mut ctitle = rest_after_fold.to_string();
                    let mut j = i + 1;
                    let mut body_lines = Vec::new();
                    let mut in_nested_fence = false;
                    while j < n && lines[j].trim().starts_with('>') {
                        let stripped = lines[j]
                            .trim()
                            .trim_start_matches('>')
                            .trim()
                            .to_string();
                        j += 1;
                        if stripped.starts_with("```") {
                            in_nested_fence = !in_nested_fence;
                            continue;
                        }
                        if in_nested_fence {
                            continue;
                        }
                        if stripped.starts_with("[!blank") || stripped.starts_with("[!multi-column") {
                            continue;
                        }
                        if let Some(h3) = stripped.strip_prefix("### ")
                            && ctitle.is_empty() {
                                ctitle = h3.trim().to_string();
                                continue;
                            }
                        if !stripped.is_empty() {
                            body_lines.push(stripped);
                        }
                    }
                    let end_line = j;
                    let body = body_lines.join("\n");
                    if ctype == "MULTI-COLUMN" && body.trim().is_empty() {
                        i = j;
                        continue;
                    }
                    let wlinks: Vec<String> = lines[i..end_line]
                        .iter()
                        .flat_map(|l| extract_wikilinks_from_line(l).into_iter().map(|(t, _)| t))
                        .collect();
                    let btags: Vec<String> = lines[i..end_line]
                        .iter()
                        .flat_map(|l| extract_tags_from_line(l))
                        .collect();
                    let id = blocks.len();
                    blocks.push(BlockItem {
                        id,
                        kind: "callout".to_string(),
                        line_start: line_1based,
                        line_end: end_line,
                        fold_end_line: end_line,
                        foldable: true,
                        collapsible: collapsible || type_collapsible,
                        default_collapsed: default_collapsed || raw_type_inner.ends_with('-'),
                        callout_type: ctype.clone(),
                        title: if ctitle.is_empty() {
                            if ctype == "MULTI-COLUMN" { "Overview".to_string() } else { ctype }
                        } else {
                            ctitle
                        },
                        text: body.clone(),
                        raw_text: lines[i..end_line].join("\n"),
                        rich_html: render_inline_rich_html(&body),
                        wikilinks: wlinks,
                        tags: btags,
                        ..Default::default()
                    });
                    i = j;
                    continue;
                }

        // 4. Table | col1 | col2 |
        if trimmed.starts_with('|') && trimmed.ends_with('|') && trimmed.len() > 2 {
            let mut j = i;
            let mut raw_rows = Vec::new();
            while j < n {
                let r = lines[j].trim();
                if r.starts_with('|') && r.ends_with('|') {
                    raw_rows.push(r.to_string());
                    j += 1;
                } else {
                    break;
                }
            }
            let parse_cells = |row_str: &str| -> Vec<String> {
                row_str[1..row_str.len() - 1]
                    .split('|')
                    .map(|c| c.trim().to_string())
                    .collect()
            };
            let headers = if !raw_rows.is_empty() {
                parse_cells(&raw_rows[0])
            } else {
                Vec::new()
            };
            let mut data_rows = Vec::new();
            for (r_idx, r_str) in raw_rows.iter().enumerate().skip(1) {
                let cells = parse_cells(r_str);
                // Skip separator row |---|---|
                let is_sep = cells
                    .iter()
                    .all(|c| !c.is_empty() && c.chars().all(|ch| matches!(ch, '-' | ':' | ' ')));
                if r_idx == 1 && is_sep {
                    continue;
                }
                data_rows.push(cells);
            }
            let end_line = j;
            let id = blocks.len();
            blocks.push(BlockItem {
                id,
                kind: "table".to_string(),
                line_start: line_1based,
                line_end: end_line,
                fold_end_line: end_line,
                foldable: data_rows.len() > 2,
                title: format!("Table ({} rows)", data_rows.len()),
                text: raw_rows.join("\n"),
                raw_text: raw_rows.join("\n"),
                table_headers: headers,
                table_rows: data_rows,
                ..Default::default()
            });
            i = j;
            continue;
        }

        // 5. Heading # .. ######
        let hashes = trimmed.chars().take_while(|c| *c == '#').count();
        if (1..=6).contains(&hashes) && trimmed[hashes..].starts_with(' ') {
            let (h_text, block_id) = split_trailing_block_id(trimmed[hashes..].trim());
            outline.push(HeadingItem {
                level: hashes,
                text: h_text.clone(),
                line: line_1based,
            });
            let wlinks = extract_wikilinks_from_line(&h_text)
                .into_iter()
                .map(|(t, _)| t)
                .collect();
            let btags = extract_tags_from_line(&h_text);
            let h_trim = h_text.trim();
            let cornell_marker = if hashes == 3 {
                if h_trim == "?" || h_trim.starts_with("? ") {
                    "CORNELL_QUESTION"
                } else if h_trim == "!" || h_trim.starts_with("! ") {
                    "CORNELL_IMPORTANT"
                } else if h_trim == "." || h_trim.starts_with(". ") {
                    "CORNELL_KEY"
                } else if h_trim.eq_ignore_ascii_case("E-")
                    || h_trim.get(..3).is_some_and(|p| p.eq_ignore_ascii_case("E- "))
                {
                    "CORNELL_EXAMPLE"
                } else if h_trim.eq_ignore_ascii_case("V-")
                    || h_trim.get(..3).is_some_and(|p| p.eq_ignore_ascii_case("V- "))
                {
                    "CORNELL_VOCAB"
                } else if h_trim.eq_ignore_ascii_case("X-")
                    || h_trim.get(..3).is_some_and(|p| p.eq_ignore_ascii_case("X- "))
                {
                    "CORNELL_REF"
                } else if h_trim.eq_ignore_ascii_case("R-")
                    || h_trim.get(..3).is_some_and(|p| p.eq_ignore_ascii_case("R- "))
                {
                    "CORNELL_RESEARCH"
                } else if h_trim == "*" || h_trim.starts_with("* ") {
                    "CORNELL_GENERAL"
                } else if h_trim.eq_ignore_ascii_case("Summary") {
                    "CORNELL_SUMMARY"
                } else {
                    ""
                }
            } else {
                ""
            };
            let id = blocks.len();
            blocks.push(BlockItem {
                id,
                kind: "heading".to_string(),
                level: hashes,
                line_start: line_1based,
                line_end: line_1based,
                fold_end_line: line_1based,
                foldable: true,
                callout_type: cornell_marker.to_string(),
                title: h_text.clone(),
                text: h_text.clone(),
                raw_text: line.clone(),
                rich_html: render_inline_rich_html(&h_text),
                wikilinks: wlinks,
                tags: btags,
                block_id,
                ..Default::default()
            });
            i += 1;
            continue;
        }

        // 6. Horizontal rule --- or ***
        if (trimmed == "---" || trimmed == "***" || trimmed == "___") && i > body_start {
            let id = blocks.len();
            blocks.push(BlockItem {
                id,
                kind: "divider".to_string(),
                line_start: line_1based,
                line_end: line_1based,
                fold_end_line: line_1based,
                text: "---".to_string(),
                raw_text: line.clone(),
                ..Default::default()
            });
            i += 1;
            continue;
        }

        // 7. Standalone image OR note/block transclusion embed ![[target(#subpath)?|alias]]
        if trimmed.starts_with("![[") && trimmed.ends_with("]]") && trimmed.len() > 5 {
            let inner = &trimmed[3..trimmed.len() - 2];
            let (target_and_sub, size_or_alt) = match inner.split_once('|') {
                Some((t, a)) => (t.trim(), a.trim()),
                None => (inner.trim(), ""),
            };
            if is_image_target(target_and_sub) {
                let id = blocks.len();
                blocks.push(BlockItem {
                    id,
                    kind: "image".to_string(),
                    line_start: line_1based,
                    line_end: line_1based,
                    fold_end_line: line_1based,
                    callout_type: size_or_alt.to_string(),
                    title: target_and_sub.rsplit('/').next().unwrap_or(target_and_sub).to_string(),
                    text: target_and_sub.to_string(),
                    raw_text: line.clone(),
                    rich_html: render_inline_rich_html(trimmed),
                    ..Default::default()
                });
                i += 1;
                continue;
            }
            let (embed_target, embed_subpath) = match target_and_sub.split_once('#') {
                Some((t, sub)) => (t.trim().to_string(), sub.trim().to_string()),
                None => (target_and_sub.to_string(), String::new()),
            };
            let display_title = if !size_or_alt.is_empty() {
                size_or_alt.to_string()
            } else if !embed_subpath.is_empty() {
                format!("{} #{}", embed_target, embed_subpath)
            } else {
                embed_target.clone()
            };
            let id = blocks.len();
            blocks.push(BlockItem {
                id,
                kind: "embed".to_string(),
                line_start: line_1based,
                line_end: line_1based,
                fold_end_line: line_1based,
                title: display_title,
                text: target_and_sub.to_string(),
                raw_text: line.clone(),
                rich_html: render_inline_rich_html(trimmed),
                embed_target,
                embed_subpath,
                ..Default::default()
            });
            i += 1;
            continue;
        }

        // 8. Outliner Bullet / Task item
        if let Some((indent, todo_state, raw_item_text)) = parse_list_or_task_line(line) {
            if !todo_state.is_empty() {
                if todo_state == "DONE" {
                    done_tasks += 1;
                } else {
                    open_tasks += 1;
                }
            }
            let (item_text, block_id) = split_trailing_block_id(&raw_item_text);
            let wlinks = extract_wikilinks_from_line(&item_text)
                .into_iter()
                .map(|(t, _)| t)
                .collect();
            let btags = extract_tags_from_line(&item_text);
            let id = blocks.len();
            blocks.push(BlockItem {
                id,
                kind: if todo_state.is_empty() {
                    "bullet".to_string()
                } else {
                    "todo".to_string()
                },
                indent,
                line_start: line_1based,
                line_end: line_1based,
                fold_end_line: line_1based,
                todo_state,
                text: item_text.clone(),
                raw_text: line.clone(),
                rich_html: render_inline_rich_html(&item_text),
                wikilinks: wlinks,
                tags: btags,
                block_id,
                ..Default::default()
            });
            i += 1;
            continue;
        }

        // 9. Quote > ...
        if let Some(q_rest) = trimmed.strip_prefix("> ").or_else(|| trimmed.strip_prefix('>')) {
            let (q_text, block_id) = split_trailing_block_id(q_rest.trim());
            let wlinks = extract_wikilinks_from_line(&q_text)
                .into_iter()
                .map(|(t, _)| t)
                .collect();
            let btags = extract_tags_from_line(&q_text);
            let id = blocks.len();
            blocks.push(BlockItem {
                id,
                kind: "quote".to_string(),
                line_start: line_1based,
                line_end: line_1based,
                fold_end_line: line_1based,
                text: q_text.clone(),
                raw_text: line.clone(),
                rich_html: render_inline_rich_html(&q_text),
                wikilinks: wlinks,
                tags: btags,
                block_id,
                ..Default::default()
            });
            i += 1;
            continue;
        }

        // 10. Paragraph line
        let (p_text, block_id) = split_trailing_block_id(trimmed);
        let wlinks = extract_wikilinks_from_line(&p_text)
            .into_iter()
            .map(|(t, _)| t)
            .collect();
        let btags = extract_tags_from_line(&p_text);
        let id = blocks.len();
        blocks.push(BlockItem {
            id,
            kind: "paragraph".to_string(),
            line_start: line_1based,
            line_end: line_1based,
            fold_end_line: line_1based,
            text: p_text.clone(),
            raw_text: line.clone(),
            rich_html: render_inline_rich_html(&p_text),
            wikilinks: wlinks,
            tags: btags,
            block_id,
            ..Default::default()
        });
        i += 1;
    }

    // Compute hierarchical fold ranges for headings and indented outliner blocks
    let block_count = blocks.len();
    for idx in 0..block_count {
        if blocks[idx].kind == "heading" {
            let h_level = blocks[idx].level;
            let mut fold_end = blocks[idx].line_end;
            for next_block in &blocks[(idx + 1)..block_count] {
                if next_block.kind == "heading" && next_block.level <= h_level {
                    break;
                }
                fold_end = next_block.line_end;
            }
            blocks[idx].fold_end_line = fold_end;
            blocks[idx].foldable = fold_end > blocks[idx].line_end;
        } else if blocks[idx].kind == "bullet" || blocks[idx].kind == "todo" {
            let base_indent = blocks[idx].indent;
            let mut fold_end = blocks[idx].line_end;
            for next_block in &blocks[(idx + 1)..block_count] {
                if (next_block.kind == "bullet" || next_block.kind == "todo")
                    && next_block.indent > base_indent
                {
                    fold_end = next_block.line_end;
                } else {
                    break;
                }
            }
            blocks[idx].fold_end_line = fold_end;
            blocks[idx].foldable = fold_end > blocks[idx].line_end;
        }
    }

    (blocks, outline, flashcards, open_tasks, done_tasks)
}
