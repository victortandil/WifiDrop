import math, cairocffi as cairo
S = 1024
def grad(ctx, x0, y0, x1, y1):
    g = cairo.LinearGradient(x0, y0, x1, y1)
    g.add_color_stop_rgb(0, 0x38/255, 0xBD/255, 0xF8/255)
    g.add_color_stop_rgb(.5, 0x81/255, 0x8C/255, 0xF8/255)
    g.add_color_stop_rgb(1, 0xF4/255, 0x72/255, 0xB6/255)
    return g

def background(ctx, rounded):
    if rounded:
        r = S * .225
        ctx.new_path(); ctx.arc(S-r, r, r, -math.pi/2, 0); ctx.arc(S-r, S-r, r, 0, math.pi/2)
        ctx.arc(r, S-r, r, math.pi/2, math.pi); ctx.arc(r, r, r, math.pi, 3*math.pi/2); ctx.close_path()
        ctx.clip()
    ctx.set_source_rgb(0x0F/255, 0x17/255, 0x2A/255); ctx.paint()
    for (cx, cy, rr, col) in [(.15, .1, .7, (0x38,0xBD,0xF8)), (.95, .25, .6, (0x81,0x8C,0xF8)), (.2, 1.0, .7, (0xF4,0x72,0xB6))]:
        g = cairo.RadialGradient(cx*S, cy*S, 0, cx*S, cy*S, rr*S)
        g.add_color_stop_rgba(0, col[0]/255, col[1]/255, col[2]/255, .38)
        g.add_color_stop_rgba(1, col[0]/255, col[1]/255, col[2]/255, 0)
        ctx.set_source(g); ctx.paint()

def symbol(ctx, scale):
    """Avión de papel volando con estela de ondas WiFi. scale = fracción del lienzo."""
    ctx.save()
    ctx.translate(S/2, S/2); ctx.scale(scale, scale); ctx.translate(-S/2 + 18, -S/2 - 22)
    ctx.set_line_cap(cairo.LINE_CAP_ROUND)
    cx, cy = 520, 530
    # Estela: ondas detrás del avión (abajo a la izquierda)
    for r, a in [(370, 1.0), (470, .75)]:
        ctx.new_path(); ctx.arc(cx, cy, r, math.radians(112), math.radians(158))
        ctx.set_line_width(54)
        g = grad(ctx, cx - r, cy, cx, cy + r); ctx.set_source(g)
        ctx.push_group(); ctx.stroke(); ctx.pop_group_to_source(); ctx.paint_with_alpha(a)
    nose, wing, tail, crease, fold = (800, 230), (220, 500), (560, 820), (470, 590), (440, 700)
    def poly(pts, src):
        ctx.new_path(); ctx.move_to(*pts[0])
        for p in pts[1:]: ctx.line_to(*p)
        ctx.close_path(); ctx.set_source(src); ctx.set_line_join(cairo.LINE_JOIN_ROUND)
        ctx.fill_preserve(); ctx.set_line_width(18); ctx.stroke()
    # Ala inferior (más oscura) y pliegue
    dark = cairo.LinearGradient(470, 590, 800, 230)
    dark.add_color_stop_rgb(0, 0x6D/255, 0x5B/255, 0xD0/255); dark.add_color_stop_rgb(1, 0xC0/255, 0x4E/255, 0x9A/255)
    poly([crease, nose, tail], dark)
    fold_src = cairo.SolidPattern(0x4C/255, 0x3D/255, 0x9E/255)
    poly([crease, tail, fold], fold_src)
    # Ala superior (clara, con degradado de la marca)
    poly([wing, nose, crease], grad(ctx, 220, 230, 800, 600))
    # Brillo sutil en el borde de ataque
    ctx.new_path(); ctx.move_to(*wing); ctx.line_to(*nose)
    ctx.set_source_rgba(1, 1, 1, .35); ctx.set_line_width(10); ctx.stroke()
    ctx.restore()

def make(path, bg=True, rounded=False, sym=True, scale=.92):
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, S, S); ctx = cairo.Context(surf)
    if bg: background(ctx, rounded)
    if sym: symbol(ctx, scale)
    surf.write_to_png(path)

d = '/home/claude/repo/assets/icon/'
make(d + 'icon.png', rounded=False)                     # Android clásico / Windows (cuadrado)
make(d + 'icon_rounded.png', rounded=True)              # vista previa / web
make(d + 'foreground.png', bg=False, scale=.70)         # ícono adaptable: dentro de la zona segura
make(d + 'background.png', sym=False)                   # fondo del ícono adaptable
