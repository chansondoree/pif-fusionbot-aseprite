-- Aseprite Fusion Bot

local M = {}

-- ==== Color conversions ====

function M.RGBToHexCode(red, green, blue)
    do return string.format('#%02x%02x%02x', red, green, blue) end
end

function M.HexCodeToRGB(hexCode)
    local red = tonumber(hexCode:sub(2, 3), 16)
    local green = tonumber(hexCode:sub(4, 5), 16)
    local blue = tonumber(hexCode:sub(6, 7), 16)
    do return {red, green, blue} end
end

-- 3x3 matrix times 3x3 matrix, or 3x3 matrix times 3-element vector
local function matMul(a, b)
    if type(b[1]) == "number" then
        local result = {}
        for i = 1, 3 do
            result[i] = a[i][1] * b[1] + a[i][2] * b[2] + a[i][3] * b[3]
        end
        return result
    end
    local result = {}
    for i = 1, 3 do
        result[i] = {}
        for j = 1, 3 do
            result[i][j] = a[i][1] * b[1][j] + a[i][2] * b[2][j] + a[i][3] * b[3][j]
        end
    end
    return result
end

local function matInverse(m)
    local a, b, c = m[1][1], m[1][2], m[1][3]
    local d, e, f = m[2][1], m[2][2], m[2][3]
    local g, h, i = m[3][1], m[3][2], m[3][3]
    local det = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g)
    return {
        {(e * i - f * h) / det, (c * h - b * i) / det, (b * f - c * e) / det},
        {(f * g - d * i) / det, (a * i - c * g) / det, (c * d - a * f) / det},
        {(d * h - e * g) / det, (b * g - a * h) / det, (a * e - b * d) / det},
    }
end

function M.RGBToLab(red, green, blue)
    local xyz = M.RGBToXYZ(red, green, blue)
    local lab = M.XYZToLab(xyz[1], xyz[2], xyz[3])
    do return lab end
end

function M.XYZToLab(xyz_x, xyz_y, xyz_z)
    -- # The illuminant of the original XYZ object. This will always match
    -- # the XYZ colorspace's native illuminant.
    local illum = {0.3457 / 0.3585, 1.00000, (1.0 - 0.3457 - 0.3585) / 0.3585}
    local temp_x = xyz_x / illum[1]
    local temp_y = xyz_y / illum[2]
    local temp_z = xyz_z / illum[3]

    local CIE_E = 216.0 / 24389.0

    if temp_x > CIE_E then
        temp_x = temp_x ^ (1.0 / 3.0)
    else
        temp_x = (7.787 * temp_x) + (16.0 / 116.0)
    end

    if temp_y > CIE_E then
        temp_y = temp_y ^ (1.0 / 3.0)
    else
        temp_y = (7.787 * temp_y) + (16.0 / 116.0)
    end


    if temp_z > CIE_E then
        temp_z = temp_z ^ (1.0 / 3.0)
    else
        temp_z = (7.787 * temp_z) + (16.0 / 116.0)
    end

    local lab_l = (116.0 * temp_y) - 16.0
    local lab_a = 500.0 * (temp_x - temp_y)
    local lab_b = 200.0 * (temp_y - temp_z)
    do return {lab_l, lab_a, lab_b} end
end

function M.RGBToXYZ(red, green, blue)
    -- # Will contain linearized RGB channels (removed the gamma func).
    local linear_channels = {}

    for _, channel in ipairs({{"r", red}, {"g", green}, {"b", blue}}) do
        local channel_name = channel[1]
        -- # sRGB companding expects values in [0, 1]
        local channel_value = channel[2] / 255.0
        if channel_value <= 0.04045 then
            linear_channels[channel_name] = channel_value / 12.92
        else
            linear_channels[channel_name] = ((channel_value + 0.055) / 1.055) ^ 2.4
        end
    end
    -- # Apply an RGB working space matrix to the XYZ values (matrix mul).
    local rgb_to_xyz = {
        {0.412424, 0.357579, 0.180464},
        {0.212656, 0.715158, 0.0721856},
        {0.0193324, 0.119193, 0.950444},
    }
    local var_matrix = {
        linear_channels["r"],
        linear_channels["g"],
        linear_channels["b"],
    }
    local xyz = matMul(rgb_to_xyz, var_matrix)
    local xyz_x = math.max(0.0, xyz[1])
    local xyz_y = math.max(0.0, xyz[2])
    local xyz_z = math.max(0.0, xyz[3])

    local xyzcolor = M.applyAdaptation(xyz_x, xyz_y, xyz_z)

    return xyzcolor
end



function M.applyAdaptation(xyz_x, xyz_y, xyz_z)
    -- """
    -- Convenience function to apply an adaptation directly to a Color object.
    -- """
    local orig_illum = {0.3127 / 0.3290, 1.00000, (1.0 - 0.3127 - 0.3290) / 0.3290}
    local targ_illum = {0.3457 / 0.3585, 1.00000, (1.0 - 0.3457 - 0.3585) / 0.3585}

    -- # Return individual X, Y, and Z coordinates.
    local m_sharp = {
        {0.8951, 0.2664, -0.1614},
        {-0.7502, 1.7135, 0.0367},
        {0.0389, -0.0685, 1.0296},
    }
    local rgb_src = matMul(m_sharp, orig_illum)
    local rgb_dst = matMul(m_sharp, targ_illum)
    local m_rat = {
        {rgb_dst[1] / rgb_src[1], 0.0, 0.0},
        {0.0, rgb_dst[2] / rgb_src[2], 0.0},
        {0.0, 0.0, rgb_dst[3] / rgb_src[3]},
    }
    -- python module uses pseudoinverse instead of inverse for m_sharp :thonking:
    -- (m_sharp is invertible, so the two are identical)
    local transform_matrix = matMul(matMul(matInverse(m_sharp), m_rat), m_sharp)

    local xyz_vector = {xyz_x, xyz_y, xyz_z}
    -- # Perform the adaptation via matrix multiplication.
    local result_vector = matMul(transform_matrix, xyz_vector)

    do return result_vector end
end


-- ==== Color difference (CIEDE2000, CMC) ====

local pi = math.pi or 3.141592653589793

local function degrees(radians)
    return radians * 180.0 / pi
end

local function radians(degrees_value)
    return degrees_value * pi / 180.0
end

local function clamp(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, value))
end

function M.delta_e_cie2000(lab_color1, lab_color2, Kl, Kc, Kh)
    Kl = Kl or 1
    Kc = Kc or 1
    Kh = Kh or 1

    local L1, a1, b1 = lab_color1[1], lab_color1[2], lab_color1[3]
    local L2, a2, b2 = lab_color2[1], lab_color2[2], lab_color2[3]

    local avg_Lp = (L1 + L2) / 2.0

    local C1 = math.sqrt(a1 * a1 + b1 * b1)
    local C2 = math.sqrt(a2 * a2 + b2 * b2)
    local avg_C1_C2 = (C1 + C2) / 2.0

    local avg_C1_C2_7 = avg_C1_C2 ^ 7.0
    local G = 0.5 * (1.0 - math.sqrt(avg_C1_C2_7 / (avg_C1_C2_7 + 25.0 ^ 7.0)))

    local a1p = (1.0 + G) * a1
    local a2p = (1.0 + G) * a2

    local C1p = math.sqrt(a1p * a1p + b1 * b1)
    local C2p = math.sqrt(a2p * a2p + b2 * b2)
    local avg_C1p_C2p = (C1p + C2p) / 2.0

    local h1p = degrees(math.atan(b1, a1p))
    if h1p < 0 then
        h1p = h1p + 360
    end

    local h2p = degrees(math.atan(b2, a2p))
    if h2p < 0 then
        h2p = h2p + 360
    end

    local avg_Hp = (h1p + h2p) / 2.0
    if math.abs(h1p - h2p) > 180 then
        avg_Hp = avg_Hp + 180
    end

    local T = 1
        - 0.17 * math.cos(radians(avg_Hp - 30))
        + 0.24 * math.cos(radians(2 * avg_Hp))
        + 0.32 * math.cos(radians(3 * avg_Hp + 6))
        - 0.2 * math.cos(radians(4 * avg_Hp - 63))

    local diff_h2p_h1p = h2p - h1p
    local delta_hp = diff_h2p_h1p
    if math.abs(diff_h2p_h1p) > 180 then
        delta_hp = delta_hp + (h2p <= h1p and 360 or -360)
    end

    local delta_Lp = L2 - L1
    local delta_Cp = C2p - C1p
    local delta_Hp = 2 * math.sqrt(C2p * C1p) * math.sin(radians(delta_hp) / 2.0)

    local avg_Lp_offset = avg_Lp - 50
    local S_L = 1 + (
        (0.015 * avg_Lp_offset * avg_Lp_offset)
        / math.sqrt(20 + avg_Lp_offset * avg_Lp_offset)
    )
    local S_C = 1 + 0.045 * avg_C1p_C2p
    local S_H = 1 + 0.015 * avg_C1p_C2p * T

    local delta_ro = 30 * math.exp(-(((avg_Hp - 275) / 25) ^ 2.0))
    local avg_C1p_C2p_7 = avg_C1p_C2p ^ 7.0
    local R_C = math.sqrt(avg_C1p_C2p_7 / (avg_C1p_C2p_7 + 25.0 ^ 7.0))
    local R_T = -2 * R_C * math.sin(radians(2 * delta_ro))

    local lightness = delta_Lp / (S_L * Kl)
    local chroma = delta_Cp / (S_C * Kc)
    local hue = delta_Hp / (S_H * Kh)

    return math.sqrt(
        lightness * lightness
        + chroma * chroma
        + hue * hue
        + R_T * chroma * hue
    )
end

function M.delta_e_cmc(lab_color1, lab_color2, pl, pc)
    pl = pl or 2
    pc = pc or 1

    local L1, a1, b1 = lab_color1[1], lab_color1[2], lab_color1[3]
    local L2, a2, b2 = lab_color2[1], lab_color2[2], lab_color2[3]

    local C1 = math.sqrt(a1 * a1 + b1 * b1)
    local C2 = math.sqrt(a2 * a2 + b2 * b2)
    local delta_L = L1 - L2
    local delta_C = C1 - C2

    local H1 = degrees(math.atan(b1, a1))
    if H1 < 0 then
        H1 = H1 + 360
    end

    local C1_2 = C1 * C1
    local F = math.sqrt((C1_2 * C1_2) / ((C1_2 * C1_2) + 1900.0))

    local T
    if H1 >= 164 and H1 <= 345 then
        T = 0.56 + math.abs(0.2 * math.cos(radians(H1 + 168)))
    else
        T = 0.36 + math.abs(0.4 * math.cos(radians(H1 + 35)))
    end

    local S_L
    if L1 < 16 then
        S_L = 0.511
    else
        S_L = (0.040975 * L1) / (1 + 0.01765 * L1)
    end

    local S_C = ((0.0638 * C1) / (1 + 0.0131 * C1)) + 0.638
    local S_H = S_C * (F * T + 1 - F)

    local delta_a = a1 - a2
    local delta_b = b1 - b2
    local delta_H_sq = -delta_C * delta_C + delta_a * delta_a + delta_b * delta_b
    local delta_H = math.sqrt(clamp(delta_H_sq, 0, math.huge))

    local denominator_L = pl * S_L
    local denominator_C = pc * S_C

    local term_L = delta_L / denominator_L
    local term_C = delta_C / denominator_C
    local term_H = delta_H / S_H

    return math.sqrt(term_L * term_L + term_C * term_C + term_H * term_H)
end


-- ==== Utilities ====

ALL_COLOR_LIMIT = 256
REFUSED_COLOR_LIMIT = 64
CONTROVERSIAL_COLOR_LIMIT = 32
CUSTOM_BASE_REFUSED_COLOR_LIMIT = 32
CUSTOM_BASE_CONTROV_COLOR_LIMIT = 20

DIFFERENCE_COLOR_LIMIT = 32
DELTA_COLOR_LIMIT = 10

CONTROVERSIAL_SIMILARITY_LIMIT = 10
REFUSED_SIMILARITY_LIMIT = 20
CUSTOM_BASE_CONTROV_SIM_LIMIT = 6
CUSTOM_BASE_REFUSED_SIM_LIMIT = 15

STEP = 3
EGG_STEP = 2
ASEPRITE_RATIO = 2

PINK = {255, 0, 255, 255}
BLACK = {0, 0, 0, 255}
WHITE = {255, 255, 255, 255}
RED = {255, 0, 0, 255}
GREEN = {0, 255, 0, 255}

if not app.sprite then
    print("No active sprite.")
    return
end

-- Returns the list of canvas RGB hex colors, the sorted list of similar pairs
-- and the transparency stats from getRGBColorListFromSprite. Like the Python
-- bot, similarity is skipped (pairs = nil) when the RGBA color count is over
-- the refused limit.
function M.getSimilarColors()
    local colorCounts, stats = M.getRGBColorListFromSprite()
    local hexColorList = {}
    for hexColor, _ in pairs(colorCounts) do
        table.insert(hexColorList, hexColor)
    end
    table.sort(hexColorList)
    if stats.rgbaColorCount > REFUSED_COLOR_LIMIT then
        return hexColorList, nil, stats
    end
    local similar_color_dict = M.get_similar_color_dict(hexColorList)
    local sorted_similar_colors = M.sort_color_dict(similar_color_dict)
    do return hexColorList, sorted_similar_colors, stats end
end

-- Returns the number of similar pairs, or -1 if similarity was skipped
function M.getSimilarity()
    local _, sorted_similar_colors = M.getSimilarColors()
    if not sorted_similar_colors then return -1 end
    do return #sorted_similar_colors end
end

-- Returns a table mapping RGB hex code -> pixel count, plus a stats table:
--   rgbaColorCount        distinct RGBA values with alpha > 0 (what the bot's
--                         color limits count: same RGB at two alphas = 2)
--   semiTransparentColors distinct RGBA values with 0 < alpha < 255, not
--                         counting pure black RGB (mirrors the bot's quirk)
--   semiTransparentPixels pixels with 0 < alpha < 255
--   hasTransparency       true if any pixel is fully transparent
-- Reads the flattened canvas of the current frame (visible layers only, with
-- opacity and blend modes applied), so it can differ from the palette.
function M.getRGBColorListFromSprite()
    local sprite = app.sprite
    local pc = app.pixelColor
    local paletteColors = {}
    local rgbaSeen = {}
    local stats = {
        rgbaColorCount = 0,
        semiTransparentColors = 0,
        semiTransparentPixels = 0,
        hasTransparency = false,
    }
    local image = Image(sprite.width, sprite.height, ColorMode.RGB)
    image:drawSprite(sprite, app.frame or 1)
    for it in image:pixels() do
        local pixelValue = it() -- get pixel
        local alpha = pc.rgbaA(pixelValue)

        if alpha == 0 then
            stats.hasTransparency = true
        else
            local r, g, b = pc.rgbaR(pixelValue), pc.rgbaG(pixelValue), pc.rgbaB(pixelValue)
            local color = M.RGBToHexCode(r, g, b)
            paletteColors[color] = (paletteColors[color] or 0) + 1

            if not rgbaSeen[pixelValue] then
                rgbaSeen[pixelValue] = true
                stats.rgbaColorCount = stats.rgbaColorCount + 1
                if alpha < 255 and r + g + b > 0 then
                    stats.semiTransparentColors = stats.semiTransparentColors + 1
                end
            end
            if alpha < 255 then
                stats.semiTransparentPixels = stats.semiTransparentPixels + 1
            end
        end
    end
    do return paletteColors, stats end
end

-- Takes a list of hex codes; returns a table mapping "hexA|hexB" -> {colors = {hexA, hexB}, delta = color_delta}
function M.get_similar_color_dict(hex_color_list)
    local color_dict = {}
    for _, color_a in ipairs(hex_color_list) do
        for _, color_b in ipairs(hex_color_list) do
            -- CMC is asymmetric (it uses color_a as the reference), so like the
            -- Python bot compare both orders; a pair counts once (stands in for
            -- Python's frozenset key) if either order is similar, keeping the
            -- delta of the last similar order, as Python's dict overwrite does.
            if color_a ~= color_b then
                local color_delta = M.getColorDelta(M.HexCodeToRGB(color_a), M.HexCodeToRGB(color_b))
                if M.isSimilar(color_delta) then
                    local lo, hi = color_a, color_b
                    if hi < lo then lo, hi = hi, lo end
                    color_dict[lo .. "|" .. hi] = {colors = {lo, hi}, delta = color_delta}
                end
            end
        end
    end
    do return color_dict end
end



function M.getColorDelta(rgb_a, rgb_b)
    local color_lab_a = M.RGBToLab(rgb_a[1], rgb_a[2], rgb_a[3])
    local color_lab_b = M.RGBToLab(rgb_b[1], rgb_b[2], rgb_b[3])
    local cie2000 = M.delta_e_cie2000(color_lab_a, color_lab_b)
    local cmc = M.delta_e_cmc(color_lab_a, color_lab_b)
    local max_difference = M.getMaxDifference(rgb_a, rgb_b)
    do return {math.floor(cie2000), math.floor(cmc), max_difference} end
end


-- Returns an array of {colors, delta} entries sorted by ascending delta
function M.sort_color_dict(some_dict)
    local sorted_list = {}
    for _, entry in pairs(some_dict) do
        table.insert(sorted_list, entry)
    end
    table.sort(sorted_list, function(x, y)
        for i = 1, 3 do
            if x.delta[i] ~= y.delta[i] then
                return x.delta[i] < y.delta[i]
            end
        end
        return x.colors[1] .. x.colors[2] < y.colors[1] .. y.colors[2]
    end)
    do return sorted_list end
end

function M.isSimilar(color_delta)
    if color_delta[1] > DELTA_COLOR_LIMIT then
        return false
    end
    if color_delta[2] > DELTA_COLOR_LIMIT then
        return false
    end
    if color_delta[3] > DIFFERENCE_COLOR_LIMIT then
        return false
    end
    do return true end
end

function M.getMaxDifference(rgb_a, rgb_b)
    local red_difference = math.abs(rgb_a[1] - rgb_b[1])
    local green_difference = math.abs(rgb_a[2] - rgb_b[2])
    local blue_difference = math.abs(rgb_a[3] - rgb_b[3])
    do return math.max(red_difference, green_difference, blue_difference) end
end

-- ==== Dialogue ====

local LIST_ROW_HEIGHT = 18
local LIST_VISIBLE_ROWS = 12
local LIST_WIDTH = 300
local SWATCH_SIZE = 14
local SCROLLBAR_WIDTH = 8
local MAX_PAIRS_SHOWN = 30

local function getStatus(count, controversialLimit, refusedLimit)
    if count > refusedLimit then
        return "Refused"
    elseif count > controversialLimit then
        return "Controversial"
    end
    return "OK"
end

local function hexToColor(hexCode)
    local rgb = M.HexCodeToRGB(hexCode)
    return Color{ r = rgb[1], g = rgb[2], b = rgb[3] }
end

-- Draws the given pairs in a canvas that scrolls with the mouse wheel or
-- by dragging the scrollbar. Left-click a swatch to set the foreground
-- color, right-click to set the background color.
function M.addPairList(dlg, pairs_list)
    local rowCount = #pairs_list
    local visibleRows = math.min(rowCount, LIST_VISIBLE_ROWS)
    local height = visibleRows * LIST_ROW_HEIGHT
    local maxScroll = (rowCount - visibleRows) * LIST_ROW_HEIGHT
    local scrollY = 0
    local dragging = false
    local swatchColors = {}
    for i, entry in ipairs(pairs_list) do
        swatchColors[i] = { hexToColor(entry.colors[1]), hexToColor(entry.colors[2]) }
    end

    local function clampScroll(y)
        return math.max(0, math.min(maxScroll, y))
    end

    local function thumbRect()
        local thumbH = math.max(16, math.floor(height * visibleRows / rowCount))
        local thumbY = 0
        if maxScroll > 0 then
            thumbY = math.floor((height - thumbH) * scrollY / maxScroll)
        end
        return thumbY, thumbH
    end

    local function scrollToMouse(mouseY)
        local _, thumbH = thumbRect()
        local track = height - thumbH
        if track > 0 then
            scrollY = clampScroll((mouseY - thumbH / 2) / track * maxScroll)
        end
    end

    -- Returns row index and swatch index (1, 2 or nil) under the mouse
    local function hitTest(x, y)
        local row = math.floor((y + scrollY) / LIST_ROW_HEIGHT) + 1
        if row < 1 or row > rowCount then return nil end
        local swatchY = (row - 1) * LIST_ROW_HEIGHT - scrollY + (LIST_ROW_HEIGHT - SWATCH_SIZE) / 2
        if y < swatchY or y >= swatchY + SWATCH_SIZE then return row, nil end
        for s = 1, 2 do
            local sx = 4 + (s - 1) * (SWATCH_SIZE + 2)
            if x >= sx and x < sx + SWATCH_SIZE then return row, s end
        end
        return row, nil
    end

    dlg:canvas{
        id = "pairList",
        width = LIST_WIDTH,
        height = height,
        onpaint = function(ev)
            local gc = ev.context
            local textColor = app.theme.color.text
            local first = math.floor(scrollY / LIST_ROW_HEIGHT) + 1
            local last = math.min(rowCount, first + visibleRows)
            for i = first, last do
                local entry = pairs_list[i]
                local y = math.floor((i - 1) * LIST_ROW_HEIGHT - scrollY)
                local sy = y + math.floor((LIST_ROW_HEIGHT - SWATCH_SIZE) / 2)
                for s = 1, 2 do
                    local sx = 4 + (s - 1) * (SWATCH_SIZE + 2)
                    gc.color = swatchColors[i][s]
                    gc:fillRect(Rectangle(sx, sy, SWATCH_SIZE, SWATCH_SIZE))
                    gc.color = textColor
                    gc:strokeRect(Rectangle(sx, sy, SWATCH_SIZE, SWATCH_SIZE))
                end
                local text = string.format("%s %s   delta: %d",
                    entry.colors[1], entry.colors[2],
                    entry.delta[1], entry.delta[2], entry.delta[3])
                local textH = gc:measureText(text).height
                gc.color = textColor
                gc:fillText(text, 4 + 2 * (SWATCH_SIZE + 2) + 6,
                    y + math.floor((LIST_ROW_HEIGHT - textH) / 2))
            end
            if maxScroll > 0 then
                local thumbY, thumbH = thumbRect()
                gc.color = Color{ r = 128, g = 128, b = 128, a = 80 }
                gc:fillRect(Rectangle(LIST_WIDTH - SCROLLBAR_WIDTH, 0, SCROLLBAR_WIDTH, height))
                gc.color = Color{ r = 128, g = 128, b = 128, a = 220 }
                gc:fillRect(Rectangle(LIST_WIDTH - SCROLLBAR_WIDTH, thumbY, SCROLLBAR_WIDTH, thumbH))
            end
        end,
        onwheel = function(ev)
            scrollY = clampScroll(scrollY + ev.deltaY * LIST_ROW_HEIGHT)
            dlg:repaint()
        end,
        onmousedown = function(ev)
            if maxScroll > 0 and ev.x >= LIST_WIDTH - SCROLLBAR_WIDTH then
                dragging = true
                scrollToMouse(ev.y)
                dlg:repaint()
                return
            end
            local row, s = hitTest(ev.x, ev.y)
            if row and s then
                if ev.button == MouseButton.RIGHT then
                    app.bgColor = swatchColors[row][s]
                else
                    app.fgColor = swatchColors[row][s]
                end
            end
        end,
        onmousemove = function(ev)
            if dragging then
                scrollToMouse(ev.y)
                dlg:repaint()
            end
        end,
        onmouseup = function()
            dragging = false
        end,
    }
end

function M.showSimilarityDialog()
    local _, similarColors, stats = M.getSimilarColors()

    local dlg = Dialog{ title = "PIF Fusion Bot: Color Similarity" }

    -- No label= on any widget: a labeled widget makes the dialog reserve a
    -- left column, which would indent the unlabeled pair-list canvas.

    local lines = {}

    -- Color limits count distinct RGBA values, as the Python bot does
    table.insert(lines, string.format("Canvas colors: %d (%s)", stats.rgbaColorCount,
        getStatus(stats.rgbaColorCount, CONTROVERSIAL_COLOR_LIMIT, REFUSED_COLOR_LIMIT)))
    if stats.semiTransparentColors > 0 then
        table.insert(lines, string.format("Semi transparent colors: %d", stats.semiTransparentColors))
    end

    if similarColors then
        table.insert(lines, string.format("Similar pairs: %d (%s)", #similarColors,
            getStatus(#similarColors, CONTROVERSIAL_SIMILARITY_LIMIT, REFUSED_SIMILARITY_LIMIT)))
    else
        table.insert(lines, "Similar pairs: skipped (too many colors)")
    end

    if stats.semiTransparentPixels > 0 then
        table.insert(lines, string.format("Semi transparent pixels: %d (Controversial)",
            stats.semiTransparentPixels))
    else
        table.insert(lines, "Semi transparent pixels: 0 (OK)")
    end
    if not stats.hasTransparency then
        table.insert(lines, "Missing transparency (Refused)")
    end

    -- Unlabeled widgets share a row until newrow() is called
    for _, line in ipairs(lines) do
        dlg:label{ text = line }
        dlg:newrow()
    end

    dlg:separator{ text = "Similar color pairs (click a swatch to pick it)" }
    if not similarColors then
        dlg:label{ text = "Too many colors to check similarity." }
    elseif #similarColors == 0 then
        dlg:label{ text = "No similar colors found." }
    else
        local shown = {}
        for i = 1, math.min(#similarColors, MAX_PAIRS_SHOWN) do
            shown[i] = similarColors[i]
        end
        M.addPairList(dlg, shown)
        if #similarColors > MAX_PAIRS_SHOWN then
            dlg:label{ text = string.format("...and %d more", #similarColors - MAX_PAIRS_SHOWN) }
        end
    end

    dlg:separator()
    dlg:button{
        text = "Refresh",
        onclick = function()
            dlg:close()
            if app.sprite then
                M.showSimilarityDialog()
            else
                app.alert("No active sprite.")
            end
        end,
    }
    dlg:button{ text = "Close", onclick = function() dlg:close() end }
    dlg:show{ wait = false }
end

M.showSimilarityDialog()
