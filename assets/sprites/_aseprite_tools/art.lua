-- City Power shared pixel-art helpers (Aseprite 1.3 Lua)
local M = {}
local atan2 = math.atan2 or math.atan

M.ROOT = "C:/Users/Lucas/Desktop/KinectGame/assets/sprites"

M.HEX = {
  ink    = "#0B0E14",
  white  = "#FFFFFF",
  slate  = "#2A3140",
  steel  = "#5C6780",
  grey   = "#8A94A6",
  silver = "#D8DEE9",
  yellow = "#FFD531",
  amber  = "#FF9E1B",
  ember  = "#F25C26",
  green  = "#3DD16A",
  pine   = "#1F8A4C",
  sky    = "#2FA8E0",
  deep   = "#1667A8",
  cyan   = "#7FE3F0",
  violet = "#B45CFF",
  brown  = "#8B5A2B",
}
M.ORDER = {"ink","white","slate","steel","grey","silver","yellow","amber",
           "ember","green","pine","sky","deep","cyan","violet","brown"}

local function h2n(s)
  local r = tonumber(s:sub(2,3),16)
  local g = tonumber(s:sub(4,5),16)
  local b = tonumber(s:sub(6,7),16)
  local a = 255
  if #s >= 9 then a = tonumber(s:sub(8,9),16) end
  return app.pixelColor.rgba(r,g,b,a)
end
M.h2n = h2n

C = {}
for k,v in pairs(M.HEX) do C[k] = h2n(v) end

function M.rgba(r,g,b,a) return app.pixelColor.rgba(r,g,b,a or 255) end

function M.fade(hex, a)
  local r = tonumber(hex:sub(2,3),16)
  local g = tonumber(hex:sub(4,5),16)
  local b = tonumber(hex:sub(6,7),16)
  return app.pixelColor.rgba(r,g,b,a)
end

function M.palette()
  local p = Palette(#M.ORDER + 1)
  p:setColor(0, Color{r=0,g=0,b=0,a=0})
  for i,k in ipairs(M.ORDER) do
    local s = M.HEX[k]
    p:setColor(i, Color{ r=tonumber(s:sub(2,3),16),
                         g=tonumber(s:sub(4,5),16),
                         b=tonumber(s:sub(6,7),16), a=255 })
  end
  return p
end

function M.alpha(v) return app.pixelColor.rgbaA(v) end

function M.img(w,h) return Image(w,h,ColorMode.RGB) end

function M.put(img,x,y,c)
  x = math.floor(x); y = math.floor(y)
  if x>=0 and y>=0 and x<img.width and y<img.height then img:drawPixel(x,y,c) end
end

function M.get(img,x,y)
  if x<0 or y<0 or x>=img.width or y>=img.height then return 0 end
  return img:getPixel(x,y)
end

function M.rect(img,x,y,w,h,c)
  for yy=math.floor(y),math.floor(y+h)-1 do
    for xx=math.floor(x),math.floor(x+w)-1 do M.put(img,xx,yy,c) end
  end
end

function M.ellipse(img,cx,cy,rx,ry,c)
  if rx<=0 or ry<=0 then return end
  for y=math.floor(cy-ry-1),math.ceil(cy+ry+1) do
    for x=math.floor(cx-rx-1),math.ceil(cx+rx+1) do
      local dx=(x+0.5-cx)/rx
      local dy=(y+0.5-cy)/ry
      if dx*dx+dy*dy <= 1.0 then M.put(img,x,y,c) end
    end
  end
end

function M.circle(img,cx,cy,r,c) M.ellipse(img,cx,cy,r,r,c) end

function M.roundRect(img,x,y,w,h,r,c)
  r = math.min(r, math.floor(math.min(w,h)/2))
  if r<=0 then M.rect(img,x,y,w,h,c); return end
  M.rect(img,x+r,y,w-2*r,h,c)
  M.rect(img,x,y+r,w,h-2*r,c)
  M.circle(img,x+r,   y+r,   r,c)
  M.circle(img,x+w-r, y+r,   r,c)
  M.circle(img,x+r,   y+h-r, r,c)
  M.circle(img,x+w-r, y+h-r, r,c)
end

function M.line(img,x0,y0,x1,y1,c,t)
  t = t or 1
  local n = math.max(math.abs(x1-x0), math.abs(y1-y0), 1)
  n = math.ceil(n)
  for i=0,n do
    local x = x0 + (x1-x0)*i/n
    local y = y0 + (y1-y0)*i/n
    if t<=1 then M.put(img,math.floor(x+0.5),math.floor(y+0.5),c)
    else M.circle(img, x+0.5, y+0.5, t/2, c) end
  end
end

function M.poly(img,pts,c)
  local miny, maxy = math.huge, -math.huge
  for _,p in ipairs(pts) do
    if p[2]<miny then miny=p[2] end
    if p[2]>maxy then maxy=p[2] end
  end
  local n=#pts
  for y=math.floor(miny)-1,math.ceil(maxy)+1 do
    local yc=y+0.5
    local xs={}
    for i=1,n do
      local a=pts[i]
      local b=pts[(i%n)+1]
      local y1,y2=a[2],b[2]
      if (y1<=yc and y2>yc) or (y2<=yc and y1>yc) then
        local t=(yc-y1)/(y2-y1)
        xs[#xs+1]=a[1]+t*(b[1]-a[1])
      end
    end
    table.sort(xs)
    local i=1
    while i < #xs do
      local x0=math.floor(xs[i]+0.5)
      local x1=math.ceil(xs[i+1]-0.5)
      for x=x0,x1 do M.put(img,x,y,c) end
      i=i+2
    end
  end
end

function M.polyLine(img,pts,c,t,closed)
  for i=1,#pts-1 do M.line(img,pts[i][1],pts[i][2],pts[i+1][1],pts[i+1][2],c,t) end
  if closed then M.line(img,pts[#pts][1],pts[#pts][2],pts[1][1],pts[1][2],c,t) end
end

-- angles in degrees, 0 = straight up, increasing clockwise
function M.ring(img,cx,cy,rOut,rIn,a0,a1,c)
  if a1<=a0 then return end
  for y=math.floor(cy-rOut-1),math.ceil(cy+rOut+1) do
    for x=math.floor(cx-rOut-1),math.ceil(cx+rOut+1) do
      local dx=x+0.5-cx
      local dy=y+0.5-cy
      local d2=dx*dx+dy*dy
      if d2<=rOut*rOut and d2>=rIn*rIn then
        local ang=math.deg(atan2(dx,-dy))
        if ang<0 then ang=ang+360 end
        if ang>=a0 and ang<a1 then M.put(img,x,y,c) end
      end
    end
  end
end

function M.polar(cx,cy,r,deg)
  local a = math.rad(deg)
  return cx + r*math.sin(a), cy - r*math.cos(a)
end

function M.outline(img,c,width,diag)
  width = width or 1
  local w,h = img.width, img.height
  local mask = {}
  for y=0,h-1 do
    local row={}
    for x=0,w-1 do row[x] = (M.alpha(img:getPixel(x,y))>0) and 1 or 0 end
    mask[y]=row
  end
  for _=1,width do
    local add={}
    for y=0,h-1 do
      local my=mask[y]
      for x=0,w-1 do
        if my[x]==0 then
          local hit = (x>0 and my[x-1]==1) or (x<w-1 and my[x+1]==1)
                   or (y>0 and mask[y-1][x]==1) or (y<h-1 and mask[y+1][x]==1)
          if (not hit) and diag then
            hit = (x>0 and y>0 and mask[y-1][x-1]==1)
               or (x<w-1 and y>0 and mask[y-1][x+1]==1)
               or (x>0 and y<h-1 and mask[y+1][x-1]==1)
               or (x<w-1 and y<h-1 and mask[y+1][x+1]==1)
          end
          if hit then add[#add+1]={x,y} end
        end
      end
    end
    for _,p in ipairs(add) do img:drawPixel(p[1],p[2],c); mask[p[2]][p[1]]=1 end
  end
end

-- standard readability finish: hard ink outline then a white rim outside it
function M.finish(img, inkW, rimW)
  M.outline(img, C.ink, inkW or 4, true)
  M.outline(img, C.white, rimW or 2, true)
end

-- friendly face: two eyes and a smile, for harmless obstacles
function M.face(img,cx,cy,s,c)
  c = c or C.ink
  s = s or 1
  M.circle(img, cx-9*s, cy, 3.4*s, c)
  M.circle(img, cx+9*s, cy, 3.4*s, c)
  for i=-7,7 do
    local x = cx + i*s
    local y = cy + 9*s + (1 - (i/7)^2) * 4*s
    M.circle(img, x, y, 1.9*s, c)
  end
end

function M.mkdir(p) app.fs.makeAllDirectories(p) end

function M.savePng(image, path)
  local s = Sprite(image.width, image.height, ColorMode.RGB)
  s:setPalette(M.palette())
  local l = s.layers[1]
  if l:cel(1) then s:deleteCel(l,1) end
  s:newCel(l, 1, image, Point(0,0))
  s:saveAs(path)
  s:close()
end

function M.sheet(frames, cols)
  cols = cols or #frames
  local rows = math.ceil(#frames/cols)
  local w,h = frames[1].width, frames[1].height
  local out = M.img(w*cols, h*rows)
  for i=1,#frames do
    local cx=(i-1)%cols
    local cy=math.floor((i-1)/cols)
    out:drawImage(frames[i], Point(cx*w, cy*h))
  end
  return out
end

-- single still: dir/name.aseprite + dir/name.png
function M.still(dir, name, image)
  M.mkdir(dir)
  local spr = Sprite(image.width, image.height, ColorMode.RGB)
  spr:setPalette(M.palette())
  spr.layers[1].name = name
  local l = spr.layers[1]
  if l:cel(1) then spr:deleteCel(l,1) end
  spr:newCel(l,1,image,Point(0,0))
  spr:saveAs(dir.."/"..name..".aseprite")
  spr:saveCopyAs(dir.."/"..name..".png")
  spr:close()
  print(string.format("  %-26s %dx%d", name, image.width, image.height))
end

-- animation: .aseprite, zero-indexed frames in dir/name_frames/, sheet dir/name_sheet.png
function M.anim(dir, name, frames, durMs, cols)
  M.mkdir(dir)
  local fdir = dir.."/"..name.."_frames"
  M.mkdir(fdir)
  local w,h = frames[1].width, frames[1].height
  local spr = Sprite(w,h,ColorMode.RGB)
  spr:setPalette(M.palette())
  spr.layers[1].name = name
  local l = spr.layers[1]
  for i=1,#frames do
    if i > #spr.frames then spr:newFrame() end
    if l:cel(i) then spr:deleteCel(l,i) end
    spr:newCel(l,i,frames[i],Point(0,0))
    spr.frames[i].duration = (durMs or 100)/1000
  end
  spr:saveAs(dir.."/"..name..".aseprite")
  spr:close()
  for i=1,#frames do
    M.savePng(frames[i], string.format("%s/%s_%02d.png", fdir, name, i-1))
  end
  local sh = M.sheet(frames, cols or #frames)
  M.savePng(sh, dir.."/"..name.."_sheet.png")
  print(string.format("  %-26s %dx%d x%d @%dms  sheet %dx%d",
        name, w, h, #frames, durMs or 100, sh.width, sh.height))
end

return M
