import Toybox.Graphics;
import Toybox.Lang;

// List styling adapted from Garmin 2FAuth, copyright (c) 2026 2FAuth for Garmin contributors (MIT).
class VaultListTheme {
    const BLACK = 0x080808;
    const BLUE = 0x193c50;
    const ACCENT = 0x65d4ff;
    const WHITE = 0xffffff;
    const MUTED = 0xaaaaaa;
    const TRACK = 0x242424;
    const ORANGE = 0xffb74d;
    const VISIBLE_ROWS = 5;

    private var _width = 0;
    private var _titleFont;
    private var _bodyFont;
    private var _labelFont;
    private var _dots = [ACCENT, 0x59d695, ORANGE, 0xae9bfb, 0xef8588];

    function draw(dc, title, rows, selected, status, favouriteIndex) {
        if (_width != dc.getWidth()) {
            _width = dc.getWidth();
            _titleFont = font("RobotoCondensedBold", 34, Graphics.FONT_MEDIUM);
            _bodyFont = font("RobotoCondensedRegular", 29, Graphics.FONT_SMALL);
            _labelFont = font("RobotoRegular", 20, Graphics.FONT_XTINY);
        }
        var height = dc.getHeight();
        var center = _width / 2;
        dc.setColor(WHITE, BLACK);
        dc.clear();
        text(dc, center, height * 0.155, _titleFont, title, scale(248), ACCENT, Graphics.TEXT_JUSTIFY_CENTER);
        if (rows.size() == 0) {
            text(dc, center, height * 0.50, _bodyFont, "No logins", scale(260), MUTED, Graphics.TEXT_JUSTIFY_CENTER);
        }
        var first = firstVisible(selected, rows.size());
        for (var line = 0; line < VISIBLE_ROWS && first + line < rows.size(); line += 1) {
            var index = first + line;
            drawRow(dc, rows[index], line, height * (0.283 + line * 0.113), index == selected, favouriteIndex);
        }
        if (rows.size() > VISIBLE_ROWS) { drawScrollRail(dc, height, first, rows.size()); }
        text(dc, center, height * 0.845, _labelFont, status, scale(230), MUTED, Graphics.TEXT_JUSTIFY_CENTER);
    }

    private function drawRow(dc, row, line, y, selected, favouriteIndex) {
        var left = scale(line == 0 || line == VISIBLE_ROWS - 1 ? 48 : 35);
        var right = _width - left;
        if (selected) {
            var rowHeight = scale(41);
            dc.setColor(BLUE, Graphics.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(left, y - rowHeight / 2, right - left, rowHeight, scale(16));
        }
        var labelX = left + scale(18);
        if (favouriteIndex != null) {
            var item = row[1];
            var dot = item[favouriteIndex] ? ORANGE : _dots[(item[0].hashCode() & 0x7fffffff) % _dots.size()];
            dc.setColor(dot, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(labelX, y, scale(4));
            labelX = left + scale(33);
        }
        text(dc, labelX, y, _bodyFont, row[0], right - labelX - scale(30), WHITE, Graphics.TEXT_JUSTIFY_LEFT);

        var arrow = right - scale(17);
        dc.setColor(selected ? ACCENT : MUTED, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(scale(2));
        dc.drawLine(arrow - scale(3), y - scale(4), arrow + scale(1), y);
        dc.drawLine(arrow + scale(1), y, arrow - scale(3), y + scale(4));
    }

    private function drawScrollRail(dc, height, first, count) {
        var top = height * 0.35;
        var rail = height * 0.30;
        var thumb = rail * VISIBLE_ROWS / count;
        if (thumb < scale(4)) { thumb = scale(4); }
        var offset = (rail - thumb) * first / (count - VISIBLE_ROWS);
        var edge = _width - scale(22);
        dc.setPenWidth(scale(3));
        dc.setColor(TRACK, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(edge, top, edge, top + rail);
        dc.setColor(ACCENT, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(edge, top + offset, edge, top + offset + thumb);
    }

    private function firstVisible(cursor, count) {
        var start = cursor - 2;
        var last = count - VISIBLE_ROWS;
        if (start < 0 || last < 0) { return 0; }
        return start > last ? last : start;
    }

    private function scale(value) { return (_width * value / 390.0).toNumber(); }

    private function font(face, size, fallback) {
        var vectorFont = Graphics.getVectorFont({:face => face, :size => scale(size)});
        return vectorFont == null ? fallback : vectorFont;
    }

    private function text(dc, x, y, type, label, width, color, justify) {
        var end = label.length();
        if (dc.getTextWidthInPixels(label, type) > width) {
            while (end > 0 && dc.getTextWidthInPixels(label.substring(0, end) + "…", type) > width) {
                end -= 1;
            }
            label = label.substring(0, end) + "…";
        }
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y, type, label, justify | Graphics.TEXT_JUSTIFY_VCENTER);
    }
}
