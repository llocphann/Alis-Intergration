.pragma library

// Pure string/cursor/word/line calculations for Nexus Vim motions & edits.

function lineBounds(text, pos) {
    var sText = String(text || "");
    var clamped = Math.max(0, Math.min(sText.length, Number(pos) || 0));
    var start = clamped > 0 ? sText.lastIndexOf("\n", clamped - 1) : -1;
    start = start === -1 ? 0 : start + 1;
    var end = sText.indexOf("\n", clamped);
    if (end === -1)
        end = sText.length;
    return {
        start: start,
        end: end,
        col: clamped - start
    };
}

function currentLineNumber(text, pos) {
    var sText = String(text || "");
    var clamped = Math.max(0, Math.min(sText.length, Number(pos) || 0));
    var line = 1;
    for (var i = 0; i < clamped; ++i) {
        if (sText.charAt(i) === "\n")
            line += 1;
    }
    return line;
}

function lineStartForLineNumber(text, targetLine) {
    var sText = String(text || "");
    var line = Math.max(1, Number(targetLine) || 1);
    if (line === 1)
        return 0;
    var curLine = 1;
    for (var i = 0; i < sText.length; ++i) {
        if (sText.charAt(i) === "\n") {
            curLine += 1;
            if (curLine === line)
                return i + 1;
        }
    }
    return sText.length;
}

function moveHorizontalPos(text, pos, delta, count) {
    var sText = String(text || "");
    var steps = Math.max(1, Number(count) || 1);
    var cur = Math.max(0, Math.min(sText.length, Number(pos) || 0));
    if (delta < 0) {
        for (var s = 0; s < steps; ++s) {
            if (cur > 0 && sText.charAt(cur - 1) !== "\n")
                cur -= 1;
            else
                break;
        }
    } else {
        for (var r = 0; r < steps; ++r) {
            if (cur < sText.length && sText.charAt(cur) !== "\n")
                cur += 1;
            else
                break;
        }
    }
    return cur;
}

function moveVerticalPos(text, pos, delta) {
    var sText = String(text || "");
    var steps = Math.abs(Number(delta) || 0);
    var dir = delta < 0 ? -1 : 1;
    var curPos = Math.max(0, Math.min(sText.length, Number(pos) || 0));
    for (var s = 0; s < steps; ++s) {
        var cur = lineBounds(sText, curPos);
        if (dir < 0) {
            if (cur.start === 0)
                break;
            var prevEnd = cur.start - 1;
            var prevStart = prevEnd > 0 ? sText.lastIndexOf("\n", prevEnd - 1) : -1;
            prevStart = prevStart === -1 ? 0 : prevStart + 1;
            var prevLen = prevEnd - prevStart;
            curPos = prevStart + Math.min(cur.col, prevLen);
        } else {
            if (cur.end >= sText.length)
                break;
            var nextStart = cur.end + 1;
            var nextEnd = sText.indexOf("\n", nextStart);
            if (nextEnd === -1)
                nextEnd = sText.length;
            var nextLen = nextEnd - nextStart;
            curPos = nextStart + Math.min(cur.col, nextLen);
        }
    }
    return curPos;
}

function wordForwardPos(text, startPos, count) {
    var sText = String(text || "");
    var i = Math.max(0, Math.min(sText.length, Number(startPos) || 0));
    var steps = Math.max(1, Number(count) || 1);
    for (var s = 0; s < steps; ++s) {
        while (i < sText.length && /\S/.test(sText.charAt(i)))
            i += 1;
        while (i < sText.length && /\s/.test(sText.charAt(i)))
            i += 1;
    }
    return i;
}

function wordEndPos(text, startPos, count) {
    var sText = String(text || "");
    var i = Math.max(0, Math.min(sText.length, Number(startPos) || 0));
    var steps = Math.max(1, Number(count) || 1);
    for (var s = 0; s < steps; ++s) {
        if (i < sText.length)
            i += 1;
        while (i < sText.length && /\s/.test(sText.charAt(i)))
            i += 1;
        while (i + 1 < sText.length && /\S/.test(sText.charAt(i + 1)))
            i += 1;
    }
    return i;
}

function wordBackwardPos(text, startPos, count) {
    var sText = String(text || "");
    var i = Math.max(0, Math.min(sText.length, Number(startPos) || 0));
    var steps = Math.max(1, Number(count) || 1);
    for (var s = 0; s < steps; ++s) {
        if (i > 0)
            i -= 1;
        while (i > 0 && /\s/.test(sText.charAt(i)))
            i -= 1;
        while (i > 0 && /\S/.test(sText.charAt(i - 1)))
            i -= 1;
    }
    return i;
}

function innerWordBounds(text, pos, around) {
    var sText = String(text || "");
    var len = sText.length;
    if (len === 0)
        return { start: 0, end: 0 };
    var p = Math.max(0, Math.min(len - 1, Number(pos) || 0));
    var isWordChar = function(ch) { return /[A-Za-z0-9_\u00C0-\u024F\u1E00-\u1EFF]/.test(ch); };
    var curIsWord = isWordChar(sText.charAt(p));
    var s = p;
    var e = p + 1;
    if (curIsWord) {
        while (s > 0 && isWordChar(sText.charAt(s - 1)))
            s -= 1;
        while (e < len && isWordChar(sText.charAt(e)))
            e += 1;
        if (around) {
            while (e < len && sText.charAt(e) === " ")
                e += 1;
        }
    } else {
        while (s > 0 && !isWordChar(sText.charAt(s - 1)) && sText.charAt(s - 1) !== "\n")
            s -= 1;
        while (e < len && !isWordChar(sText.charAt(e)) && sText.charAt(e) !== "\n")
            e += 1;
    }
    return { start: s, end: e };
}
