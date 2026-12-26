"""SDL input regressions run against its headless offscreen driver."""

import ctypes

import pytest

from telemachus_client.display import SdlDisplay


def test_software_rendering_when_acceleration_is_unavailable(monkeypatch):
    monkeypatch.setenv("SDL_VIDEODRIVER", "offscreen")
    sdl = pytest.importorskip("sdl2")
    create_renderer = sdl.SDL_CreateRenderer
    requested = []

    def renderer(window, index, flags):
        requested.append(flags)
        if flags == sdl.SDL_RENDERER_ACCELERATED:
            return None
        return create_renderer(window, index, flags)

    monkeypatch.setattr(sdl, "SDL_CreateRenderer", renderer)
    disp = SdlDisplay(fullscreen=False)
    try:
        disp.open(64, 48)
        disp.present(bytes([128]) * (64 * 48 * 3 // 2))
        assert requested == [sdl.SDL_RENDERER_ACCELERATED, sdl.SDL_RENDERER_SOFTWARE]
    finally:
        disp.close()


@pytest.fixture
def display(monkeypatch):
    monkeypatch.setenv("SDL_VIDEODRIVER", "offscreen")
    sdl = pytest.importorskip("sdl2")
    touches = []
    disp = SdlDisplay(on_touch=lambda *args: touches.append(args), fullscreen=False,
                      motion_min_interval_s=0)
    try:
        disp.open(64, 48)
    except RuntimeError as exc:
        disp.close()
        pytest.skip(f"SDL offscreen driver unavailable: {exc}")
    sdl.SDL_FlushEvents(sdl.SDL_FIRSTEVENT, sdl.SDL_LASTEVENT)
    yield disp, sdl, touches
    disp.close()
    sdl.SDL_SetModState(0)


def push(disp, sdl, kind, **fields):
    event = sdl.SDL_Event()
    event.type = kind
    if kind in (sdl.SDL_MOUSEBUTTONDOWN, sdl.SDL_MOUSEBUTTONUP):
        event.button.button = fields.get("button", sdl.SDL_BUTTON_LEFT)
        event.button.x, event.button.y = fields.get("x", 16), fields.get("y", 12)
    elif kind == sdl.SDL_MOUSEMOTION:
        event.motion.x, event.motion.y = 32, 24
    elif kind == sdl.SDL_WINDOWEVENT:
        event.window.event = fields["window_event"]
    elif kind == sdl.SDL_KEYDOWN:
        event.key.keysym.sym = fields["key"]
    assert sdl.SDL_PushEvent(ctypes.byref(event)) == 1
    disp.poll()


def test_hud_updates_once_per_second_and_toggles_immediately(display, monkeypatch):
    disp, sdl, _ = display
    titles = []
    monkeypatch.setattr(sdl, "SDL_SetWindowTitle", lambda window, title: titles.append(title))
    monkeypatch.setattr("telemachus_client.display.time.monotonic", lambda: now)
    now = 0.0
    push(disp, sdl, sdl.SDL_KEYDOWN, key=sdl.SDLK_F1)
    for tick in range(501):
        now = tick / 500
        disp.set_stats(60 - now, 10, 5)
    assert len(titles) == 2
    assert b"60.0 fps" in titles[0] and b"59.0 fps" in titles[1]
    push(disp, sdl, sdl.SDL_KEYDOWN, key=sdl.SDLK_F1)
    disp.set_stats(55, 10, 5)
    assert titles[-1] == b"Telemachus"
    push(disp, sdl, sdl.SDL_KEYDOWN, key=sdl.SDLK_F1)
    disp.set_stats(55, 10, 5)
    assert b"55.0 fps" in titles[-1]


@pytest.mark.parametrize("window_size,point,destination", [
    ((64, 48), (16, 12), (0, 0, 64, 48)),
    ((64, 64), (16, 20), (0, 8, 64, 48)),
    ((96, 48), (32, 12), (16, 0, 64, 48)),
])
def test_render_output_size_keeps_input_in_window_coordinates(
    display, monkeypatch, window_size, point, destination,
):
    disp, sdl, touches = display
    sdl.SDL_SetWindowSize(disp._window, *window_size)
    disp._sync_window_size()
    sdl.SDL_FlushEvents(sdl.SDL_FIRSTEVENT, sdl.SDL_LASTEVENT)
    destinations = []

    def output_size(renderer, width, height):
        assert renderer is disp._renderer
        width.value, height.value = window_size[0] * scale, window_size[1] * scale
        return 0

    def render_copy(renderer, texture, source, dest):
        destinations.append((dest.x, dest.y, dest.w, dest.h))
        return 0

    monkeypatch.setattr(sdl, "SDL_GetRendererOutputSize", output_size)
    monkeypatch.setattr(sdl, "SDL_RenderCopy", render_copy)
    # Query on each frame so a change in display scaling updates the destination.
    for scale in (1, 2):
        disp.present(bytes([128]) * (64 * 48 * 3 // 2))
        assert destinations[-1] == tuple(value * scale for value in destination)
        assert (disp.win_w, disp.win_h) == window_size

    push(disp, sdl, sdl.SDL_MOUSEBUTTONDOWN, button=sdl.SDL_BUTTON_RIGHT,
         x=point[0], y=point[1])
    assert touches == [(0.25, 0.25, 0, 2, 0.75, 0.75)]
    push(disp, sdl, sdl.SDL_WINDOWEVENT, window_event=sdl.SDL_WINDOWEVENT_FOCUS_LOST)
    assert touches[-1] == (0.25, 0.25, 2, 2, 0.75, 0.75)
    assert len(touches) == 2


@pytest.mark.parametrize("result,output_size", [
    (-1, (128, 96)),
    (0, (0, 96)),
    (0, (128, 0)),
    (0, (-1, 96)),
])
def test_unavailable_render_output_size_falls_back_to_window(display, monkeypatch, result, output_size):
    disp, sdl, _ = display
    destinations = []

    def get_output_size(renderer, width, height):
        width.value, height.value = output_size
        return result

    def render_copy(renderer, texture, source, dest):
        destinations.append((dest.x, dest.y, dest.w, dest.h))
        return 0

    monkeypatch.setattr(sdl, "SDL_GetRendererOutputSize", get_output_size)
    monkeypatch.setattr(sdl, "SDL_RenderCopy", render_copy)
    disp.present(bytes([128]) * (64 * 48 * 3 // 2))
    assert destinations == [(0, 0, 64, 48)]


@pytest.mark.parametrize("ending", ["focus", "resize", "size_changed", "window_close", "quit", "escape", "close"])
def test_interrupted_gesture_sends_exactly_one_up(display, ending):
    disp, sdl, touches = display
    push(disp, sdl, sdl.SDL_MOUSEBUTTONDOWN)
    push(disp, sdl, sdl.SDL_MOUSEMOTION)
    assert [t[2] for t in touches] == [0, 1]
    if ending == "close":
        disp.close()
    elif ending == "quit":
        push(disp, sdl, sdl.SDL_QUIT)
    elif ending == "escape":
        push(disp, sdl, sdl.SDL_KEYDOWN, key=sdl.SDLK_ESCAPE)
    else:
        window_event = {
            "focus": sdl.SDL_WINDOWEVENT_FOCUS_LOST,
            "resize": sdl.SDL_WINDOWEVENT_RESIZED,
            "size_changed": sdl.SDL_WINDOWEVENT_SIZE_CHANGED,
            "window_close": sdl.SDL_WINDOWEVENT_CLOSE,
        }[ending]
        push(disp, sdl, sdl.SDL_WINDOWEVENT, window_event=window_event)
    assert [t[2] for t in touches] == [0, 1, 2]
    assert touches[-1][:2] == touches[-2][:2]
    assert not disp._left_down
    disp.close()
    assert len(touches) == 3


@pytest.mark.parametrize("button,shift", [(1, True), (3, False)])
def test_two_pointer_count_survives_modifier_release_and_focus_loss(display, button, shift):
    disp, sdl, touches = display
    sdl.SDL_SetModState(sdl.KMOD_LSHIFT if shift else 0)
    push(disp, sdl, sdl.SDL_MOUSEBUTTONDOWN, button=button)
    sdl.SDL_SetModState(0)
    push(disp, sdl, sdl.SDL_MOUSEMOTION)
    push(disp, sdl, sdl.SDL_WINDOWEVENT, window_event=sdl.SDL_WINDOWEVENT_FOCUS_LOST)
    assert [t[2] for t in touches] == [0, 1, 2]
    assert [t[3] for t in touches] == [2, 2, 2]
    assert touches[-1][:2] + touches[-1][3:] == touches[-2][:2] + touches[-2][3:]
    # A physical release after focus returns must not send a second UP.
    push(disp, sdl, sdl.SDL_WINDOWEVENT, window_event=sdl.SDL_WINDOWEVENT_FOCUS_GAINED)
    push(disp, sdl, sdl.SDL_MOUSEBUTTONUP, button=button)
    assert len(touches) == 3


def test_right_button_up_keeps_two_pointer_gesture(display):
    disp, sdl, touches = display
    push(disp, sdl, sdl.SDL_MOUSEBUTTONDOWN, button=3)
    push(disp, sdl, sdl.SDL_MOUSEBUTTONUP, button=3)
    assert [t[2] for t in touches] == [0, 2]
    assert [t[3] for t in touches] == [2, 2]


def test_unrelated_button_release_does_not_end_drag(display):
    disp, sdl, touches = display
    push(disp, sdl, sdl.SDL_MOUSEBUTTONDOWN)
    push(disp, sdl, sdl.SDL_MOUSEBUTTONUP, button=3)
    push(disp, sdl, sdl.SDL_MOUSEMOTION)
    push(disp, sdl, sdl.SDL_MOUSEBUTTONUP)
    assert [t[2] for t in touches] == [0, 1, 2]
