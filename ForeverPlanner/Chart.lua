-- Day charts, shared by the Trends tab and the Characters tab's profit chart: pools, sharp lines, the gold grid on the
-- left and "how long ago" under the axis.

local _, Planner = ...
local Style = Planner.Style
local Chart = {}
Planner.Chart = Chart

function Chart.SetColor(texture, colorName, alpha)
	local rgb = Style.color[colorName]
	texture:SetColorTexture(rgb[1], rgb[2], rgb[3], alpha or 1)
end

function Chart.DateText(clockTime)
	return date("%a ", clockTime) .. tonumber(date("%d", clockTime)) .. date(" %b", clockTime)
end

function Chart.AgoText(daysAgo)
	if daysAgo <= 0 then return "Today" end
	if daysAgo == 1 then return "Yesterday" end
	if daysAgo < 14 then return daysAgo .. " days ago" end
	if daysAgo < 63 then return math.floor(daysAgo / 7 + 0.5) .. " weeks ago" end
	return math.floor(daysAgo / 30 + 0.5) .. " months ago"
end

-- A pool of lines, textures or frames that a redraw hands out again from the first.
function Chart.NewPool(create)
	local pool = { items = {}, used = 0 }
	function pool:Take()
		self.used = self.used + 1
		local item = self.items[self.used]
		if not item then
			item = create()
			self.items[self.used] = item
		end
		item:Show()
		return item
	end
	function pool:Finish()
		for index = self.used + 1, #self.items do self.items[index]:Hide() end
		self.used = 0
	end
	return pool
end

-- Thickness in screen pixels, so a line is as sharp at any UI scale. A wider, faint line under it softens the steps
-- of a slanted line.
function Chart.DrawLine(pool, frame, x0, y0, x1, y1, colorName, pixels, alpha, isSoft)
	local pixel = Style.PixelSize()
	local layers = isSoft and { { pixels + 1.5, 0.3 }, { pixels, 1 } } or { { pixels, 1 } }
	for _, layer in ipairs(layers) do
		local line = pool:Take()
		line:SetThickness(layer[1] * pixel)
		Chart.SetColor(line, colorName, (alpha or 1) * layer[2])
		line:SetStartPoint("BOTTOMLEFT", frame, x0, y0)
		line:SetEndPoint("BOTTOMLEFT", frame, x1, y1)
	end
end

-- A step of 1, 2 or 5 times a power of 10 that splits range into at most 5 parts.
function Chart.NiceStep(range)
	local magnitude = 10 ^ math.floor(math.log10(math.max(range, 1)))
	for _, factor in ipairs({ 1, 2, 5, 10 }) do
		if range / (factor * magnitude) <= 5 then return factor * magnitude end
	end
	return 10 * magnitude
end

-- A dot with a ring of the card's color, for a line's last day or the hovered day.
function Chart.CreateDot(parent, colorName)
	local dot = CreateFrame("Frame", nil, parent)
	dot:SetSize(12, 12)
	dot:SetFrameLevel(parent:GetFrameLevel() + 3)
	Style.Pill(dot, 12, "panel2", 1, "ARTWORK")
	local inner = CreateFrame("Frame", nil, dot)
	inner:SetSize(8, 8)
	inner:SetPoint("CENTER")
	dot.fill = Style.Pill(inner, 8, colorName, 1, "OVERLAY")
	return dot
end

-- chart.plot is the frame lines draw in; chart.texts and chart.gridLines are pools.
function Chart.AddAxisText(chart, text, point, x, y, justify, colorName)
	local label = chart.texts:Take()
	Style.SetTextColor(label, colorName)
	label:SetText(text)
	label:SetJustifyH(justify)
	label:ClearAllPoints()
	label:SetPoint(point, chart.plot, "BOTTOMLEFT", math.floor(x + 0.5), math.floor(y + 0.5))
end

-- Gold lines from 0 to high with their values on the left, and how long ago under the axis: every 2 days for 7 days,
-- every week up to 70 days, else every 4 weeks; never on top of "Today" or the label before.
function Chart.DrawAxes(chart, high, step, plotWidth, plotHeight, span, x)
	for value = 0, high, step do
		local y = value / high * plotHeight
		Chart.DrawLine(chart.gridLines, chart.plot, 0, y, plotWidth, y, "white", 1, value == 0 and 0.12 or 0.05)
		Chart.AddAxisText(chart, Style.GoldText(value), "RIGHT", -10, y, "RIGHT", "faint")
	end
	local labelStep, labelGap = span <= 10 and 2 or span <= 70 and 7 or 28, 90
	local lastLabelX = plotWidth
	Chart.AddAxisText(chart, "Today", "TOPRIGHT", plotWidth, -6, "RIGHT", "textDim")
	for daysAgo = labelStep, span, labelStep do
		local labelX = x(daysAgo)
		if lastLabelX - labelX >= labelGap and labelX >= labelGap / 2 then
			Chart.AddAxisText(chart, Chart.AgoText(daysAgo), "TOP", labelX, -6, "CENTER", "textDim")
			lastLabelX = labelX
		end
	end
	chart.texts:Finish()
	chart.gridLines:Finish()
end
