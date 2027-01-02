use crate::catalog::{Item, Page, Shelf};
use crate::{App, ICONS, View};
use rust_glass::input::Key;
use rust_glass::prelude::*;
use crate::player::Repeat;

const SIDE: f32 = 236.0;
const QUEUE: f32 = 300.0;
const SHELVES: [&str; 24] = [
    "s0", "s1", "s2", "s3", "s4", "s5", "s6", "s7", "s8", "s9", "s10", "s11", "s12", "s13", "s14", "s15", "s16", "s17",
    "s18", "s19", "s20", "s21", "s22", "s23",
];
const ACCENT: Color = Color::hex(0xfa2d48);

#[derive(Clone, Copy)]
enum Glyph {
    Shuffle,
    Repeat,
    Queue,
}

fn style(size: f32, weight: Weight, width: f32) -> TextStyle {
    TextStyle::new(size).weight(weight).truncate(width.max(10.0))
}

fn write(ui: &mut Ui, at: Vec2, text: &str, style: TextStyle, color: Color) {
    let layout = ui.layout_text(text, &style);
    ui.painter().text(at, &layout, color);
}

fn clock(seconds: f64) -> String {
    let total = seconds.max(0.0) as u64;
    format!("{}:{:02}", total / 60, total % 60)
}

fn placeholder(ui: &mut Ui, area: Rect, corner: f32) {
    let fill = ui.surface.fill_color();
    ui.painter().fill(area, corner, fill);
    let color = ui.surface.secondary_color();
    ui.painter().icon(area.center(), area.width() * 0.35, Icon::Music, color);
}

fn cover(app: &mut App, ui: &mut Ui, url: Option<&str>, area: Rect, corner: f32) {
    let wake = ui.ctx.waker();
    match app.images.get(url, wake) {
        Some(id) => ui.painter().image(area, corner, id, rect(0.0, 0.0, 1.0, 1.0), Color::WHITE),
        None => placeholder(ui, area, corner),
    }
}

fn glyph(ui: &mut Ui, center: Vec2, glyph: Glyph, color: Color) {
    let mut p = ui.painter();
    let mut line = |a: (f32, f32), b: (f32, f32)| {
        p.line(center + vec2(a.0, a.1), center + vec2(b.0, b.1), 1.8, color)
    };
    match glyph {
        Glyph::Shuffle => {
            line((-8.0, -5.0), (-4.0, -5.0));
            line((-4.0, -5.0), (4.0, 5.0));
            line((4.0, 5.0), (8.0, 5.0));
            line((-8.0, 5.0), (-4.0, 5.0));
            line((-4.0, 5.0), (4.0, -5.0));
            line((4.0, -5.0), (8.0, -5.0));
            line((5.0, -8.0), (8.0, -5.0));
            line((5.0, -2.0), (8.0, -5.0));
            line((5.0, 2.0), (8.0, 5.0));
            line((5.0, 8.0), (8.0, 5.0));
        }
        Glyph::Repeat => {
            line((-7.0, -5.0), (7.0, -5.0));
            line((7.0, -5.0), (7.0, 1.0));
            line((7.0, 5.0), (-7.0, 5.0));
            line((-7.0, 5.0), (-7.0, -1.0));
            line((4.0, -8.0), (7.0, -5.0));
            line((-4.0, 8.0), (-7.0, 5.0));
        }
        Glyph::Queue => {
            for y in [-6.0, 0.0, 6.0] {
                line((-8.0, y), (-7.0, y));
                line((-3.0, y), (8.0, y));
            }
        }
    }
}

fn round(ui: &mut Ui, size: f32) -> Response {
    let r = ui.allocate_response(vec2(size, size), Sense::Click);
    if r.hovered {
        let fill = ui.surface.fill_color();
        ui.painter().fill(r.rect, Corner::Capsule, fill);
    }
    r
}

fn icon_button(ui: &mut Ui, icon: Icon, size: f32, color: Color) -> bool {
    let r = round(ui, size + 14.0);
    ui.painter().icon(r.rect.center(), size, icon, color);
    r.clicked
}

fn glyph_button(ui: &mut Ui, kind: Glyph, color: Color) -> bool {
    let r = round(ui, 30.0);
    glyph(ui, r.rect.center(), kind, color);
    r.clicked
}

fn pill(ui: &mut Ui, label: &str, icon: Icon) -> bool {
    let r = ui.allocate_response(vec2(124.0, 38.0), Sense::Click);
    let fill = if r.hovered { ui.surface.strong_fill_color() } else { ui.surface.fill_color() };
    ui.painter().fill(r.rect, Corner::Capsule, fill);
    ui.painter().icon(r.rect.min + vec2(34.0, 19.0), 15.0, icon, ACCENT);
    write(ui, r.rect.min + vec2(52.0, 10.0), label, style(15.0, Weight::Semibold, 70.0), ACCENT);
    r.clicked
}

fn side_row(ui: &mut Ui, icon: Icon, label: &str, selected: bool) -> bool {
    let width = ui.available_width();
    let r = ui.allocate_response(vec2(width, 34.0), Sense::Click);
    if selected || r.hovered {
        let fill = if selected { ui.surface.strong_fill_color() } else { ui.surface.fill_color() };
        ui.painter().fill(r.rect, 10.0, fill);
    }
    ui.painter().icon(r.rect.min + vec2(18.0, 17.0), 17.0, icon, ACCENT);
    let weight = if selected { Weight::Semibold } else { Weight::Medium };
    let color = ui.surface.text_color();
    write(ui, r.rect.min + vec2(38.0, 8.0), label, style(14.0, weight, width - 44.0), color);
    r.clicked
}

pub fn sidebar(app: &mut App, ctx: &mut Context) {
    let area = rect(12.0, 12.0, SIDE, ctx.screen.height() - 24.0);
    Panel::new("sidebar", area).corner(22.0).padding(12.0).show(ctx, |ui| {
        ui.space(6.0);
        let mut query = std::mem::take(&mut app.query);
        let field = ui.search_field(&mut query, "Rechercher");
        app.query = query;
        if field.changed {
            app.search_due = Some(std::time::Instant::now() + std::time::Duration::from_millis(450));
            app.open(View::Search);
        }
        if ui.ctx.input.key(Key::Enter) && !app.query.trim().is_empty() {
            app.search_now();
        }
        ui.space(10.0);
        for (icon, label, view) in [
            (Icon::Home, "Accueil", View::Home),
            (Icon::Grid, "Nouveau", View::New),
            (Icon::Mic, "Podcasts", View::Podcasts),
        ] {
            if side_row(ui, icon, label, app.view == view) {
                app.open(view);
            }
        }
        ui.space(12.0);
        ui.caption("Bibliothèque");
        if side_row(ui, Icon::Clock, "Écoutés récemment", app.view == View::Recent) {
            app.open(View::Recent);
        }
        ui.space(12.0);
        if side_row(ui, Icon::Gear, "Réglages", app.view == View::Settings) {
            app.open(View::Settings);
        }
    });
}

fn card(app: &mut App, ui: &mut Ui, item: &Item, width: f32) -> bool {
    let r = ui.allocate_response(vec2(width, width + 44.0), Sense::Click);
    let art = Rect::from_min_size(r.rect.min, vec2(width, width));
    let round_art = item.browse_id.as_deref().is_some_and(|id| id.starts_with("UC"));
    cover(app, ui, item.art.as_deref(), art, if round_art { width / 2.0 } else { 10.0 });
    if r.hovered {
        ui.painter().stroke(art, if round_art { width / 2.0 } else { 10.0 }, 2.0, ACCENT);
    }
    let (main, sub) = (ui.surface.text_color(), ui.surface.secondary_color());
    write(ui, r.rect.min + vec2(2.0, width + 6.0), &item.title, style(13.5, Weight::Medium, width - 4.0), main);
    write(ui, r.rect.min + vec2(2.0, width + 24.0), &item.subtitle, style(12.5, Weight::Regular, width - 4.0), sub);
    r.clicked
}

fn shelf_row(app: &mut App, ui: &mut Ui, shelf: &Shelf, index: usize) {
    ui.subheading(&shelf.title);
    let width = 164.0;
    ScrollArea::horizontal().id(SHELVES[index % SHELVES.len()]).height(width + 50.0).show(ui, |ui| {
        for item in shelf.items.iter().take(30) {
            if card(app, ui, item, width) {
                app.activate(item, &shelf.items);
            }
        }
    });
    ui.space(14.0);
}

fn shelf_grid(app: &mut App, ui: &mut Ui, shelf: &Shelf) {
    ui.subheading(&shelf.title);
    let available = ui.available_width();
    let columns = ((available + 14.0) / 180.0).floor().max(2.0) as usize;
    let width = ((available - 14.0 * (columns - 1) as f32) / columns as f32).floor().min(220.0);
    for row in shelf.items.chunks(columns) {
        ui.horizontal(|ui| {
            for item in row {
                if card(app, ui, item, width) {
                    app.activate(item, &shelf.items);
                }
            }
        });
    }
    ui.space(14.0);
}

fn track_row(app: &mut App, ui: &mut Ui, number: usize, item: &Item, compact: bool) -> bool {
    let width = ui.available_width();
    let r = ui.allocate_response(vec2(width, 48.0), Sense::Click);
    let current = app.player.current().is_some_and(|c| c.video_id == item.video_id && c.video_id.is_some());
    if r.hovered || (number % 2 == 0 && !compact) {
        let fill = ui.surface.fill_color();
        ui.painter().fill(r.rect, 8.0, fill);
    }
    let (main, sub) = (ui.surface.text_color(), ui.surface.secondary_color());
    let main = if current { ACCENT } else { main };
    let mut x = 10.0;
    if !compact {
        write(ui, r.rect.min + vec2(x, 15.0), &number.to_string(), style(13.0, Weight::Regular, 30.0), sub);
        x += 34.0;
    }
    let art = Rect::from_min_size(r.rect.min + vec2(x, 5.0), vec2(38.0, 38.0));
    cover(app, ui, item.art.as_deref(), art, 6.0);
    x += 48.0;
    let room = width - x - if compact { 8.0 } else { 70.0 };
    write(ui, r.rect.min + vec2(x, 7.0), &item.title, style(14.0, Weight::Medium, room), main);
    write(ui, r.rect.min + vec2(x, 26.0), &item.subtitle, style(12.5, Weight::Regular, room), sub);
    if !compact {
        if let Some(duration) = &item.duration {
            write(ui, r.rect.min + vec2(width - 52.0, 16.0), duration, style(12.5, Weight::Regular, 50.0), sub);
        }
    }
    r.clicked
}

fn detail(app: &mut App, ui: &mut Ui, page: &Page) {
    if icon_button(ui, Icon::ChevronLeft, 18.0, ACCENT) {
        app.back();
    }
    ui.space(8.0);
    let width = ui.available_width();
    let side = (width * 0.3).clamp(160.0, 270.0);
    let head = ui.allocate(vec2(width, side));
    let art = Rect::from_min_size(head.min, vec2(side, side));
    cover(app, ui, page.art.as_deref(), art, 14.0);
    let (main, sub) = (ui.surface.text_color(), ui.surface.secondary_color());
    let left = head.min + vec2(side + 28.0, side * 0.28);
    let room = width - side - 30.0;
    write(ui, left, &page.title, style(28.0, Weight::Bold, room), main);
    write(ui, left + vec2(0.0, 40.0), &page.subtitle, style(15.0, Weight::Medium, room), sub);
    let buttons = Rect::from_min_size(left + vec2(0.0, side * 0.72 - 42.0 - side * 0.0), vec2(room, 40.0));
    if !page.tracks.is_empty() {
        ui.row_in_rect("actions", buttons, |ui| {
            if pill(ui, "Lecture", Icon::Play) {
                app.player.shuffle = false;
                app.play(page.tracks.clone(), 0);
            }
            if pill(ui, "Aléatoire", Icon::ChevronsRight) {
                app.player.shuffle = true;
                app.play(page.tracks.clone(), 0);
                app.player.next(false);
            }
        });
    }
    ui.space(20.0);
    for (i, track) in page.tracks.iter().enumerate() {
        if track_row(app, ui, i + 1, track, false) {
            app.play(page.tracks.clone(), i);
        }
    }
    ui.space(20.0);
    for (i, shelf) in page.shelves.iter().enumerate() {
        shelf_row(app, ui, shelf, i);
    }
}

fn settings(app: &mut App, ui: &mut Ui) {
    ui.heading("Réglages");
    ui.space(12.0);
    let mut dark = app.state.dark;
    if ui.toggle(&mut dark, "Thème sombre").changed {
        app.state.dark = dark;
        app.state.save();
    }
    ui.space(18.0);
    ui.subheading("Icône de la fenêtre");
    ui.secondary("Appliquée au prochain démarrage. Sans choix : claire ou sombre selon le thème.");
    ui.space(8.0);
    let width = ui.available_width();
    let columns = (width / 104.0).floor().max(3.0) as usize;
    for row in ICONS.chunks(columns) {
        ui.horizontal(|ui| {
            for (key, label, _) in row {
                let r = ui.allocate_response(vec2(90.0, 112.0), Sense::Click);
                let art = Rect::from_min_size(r.rect.min + vec2(9.0, 4.0), vec2(72.0, 72.0));
                if let Some(id) = app.icon_previews.get(key) {
                    ui.painter().image(art, 16.0, *id, rect(0.0, 0.0, 1.0, 1.0), Color::WHITE);
                }
                if app.state.icon == *key {
                    ui.painter().stroke(art.expand(3.0), 19.0, 2.5, ACCENT);
                }
                let color = ui.surface.text_color();
                write(ui, r.rect.min + vec2(6.0, 86.0), label, style(12.0, Weight::Medium, 84.0), color);
                if r.clicked {
                    app.state.icon = (*key).to_owned();
                    app.state.save();
                }
            }
        });
    }
}

fn status(app: &mut App, ui: &mut Ui, key: &str) -> bool {
    if let Some(error) = app.errors.get(key).cloned() {
        ui.label("Chargement impossible");
        ui.secondary(&error);
        if ui.button("Réessayer").clicked {
            app.retry(key);
        }
        return true;
    }
    if app.pending.contains(key) {
        ui.add(Spinner::new());
        return true;
    }
    false
}

pub fn content(app: &mut App, ctx: &mut Context) {
    let screen = ctx.screen;
    let right = if app.queue_open { QUEUE + 24.0 } else { 0.0 };
    let area = Rect {
        min: vec2(SIDE + 40.0, 0.0),
        max: vec2(screen.max.x - 24.0 - right, screen.max.y),
    };
    let view = app.view.clone();
    region(ctx, "content", area, |ui| {
        ScrollArea::new().id(view.scroll_id()).insets(26.0, 110.0).show(ui, |ui| match &view {
            View::Settings => settings(app, ui),
            View::Home | View::New | View::Podcasts => {
                let title = match view {
                    View::Home => "Accueil",
                    View::New => "Nouveau",
                    _ => "Podcasts",
                };
                ui.heading(title);
                ui.space(10.0);
                let key = view.key();
                if !status(app, ui, &key) {
                    let shelves = app.feeds.get(&key).cloned().unwrap_or_default();
                    if shelves.is_empty() {
                        ui.secondary("Rien à afficher.");
                    }
                    for (i, shelf) in shelves.iter().enumerate() {
                        if view == View::Podcasts {
                            shelf_grid(app, ui, shelf);
                        } else {
                            shelf_row(app, ui, shelf, i);
                        }
                    }
                }
            }
            View::Search => {
                ui.heading("Recherche");
                ui.space(10.0);
                if !status(app, ui, "search") {
                    let results = app.results.clone();
                    if results.is_empty() {
                        ui.secondary("Tape un titre, un artiste ou un album.");
                    }
                    for (i, item) in results.iter().enumerate() {
                        if track_row(app, ui, i + 1, item, true) {
                            app.activate(item, std::slice::from_ref(item));
                        }
                    }
                }
            }
            View::Recent => {
                ui.heading("Écoutés récemment");
                ui.space(10.0);
                let recent = app.state.recent.clone();
                if recent.is_empty() {
                    ui.secondary("Les titres que tu écoutes apparaîtront ici.");
                }
                for (i, item) in recent.iter().enumerate() {
                    if track_row(app, ui, i + 1, item, false) {
                        app.play(recent.clone(), i);
                    }
                }
            }
            View::Page(id) => {
                if !status(app, ui, id) {
                    if let Some(page) = app.pages.get(id).cloned() {
                        detail(app, ui, &page);
                    }
                }
            }
        });
    });
}

pub fn queue(app: &mut App, ctx: &mut Context) {
    if !app.queue_open {
        return;
    }
    let screen = ctx.screen;
    let area = rect(screen.max.x - QUEUE - 12.0, 12.0, QUEUE, screen.height() - 116.0);
    Panel::new("queue", area).corner(22.0).padding(12.0).show(ctx, |ui| {
        ui.subheading("À suivre");
        let tracks = app.player.queue.clone();
        if tracks.is_empty() {
            ui.secondary("File d'attente vide.");
        }
        ScrollArea::new().id("queue-list").show(ui, |ui| {
            for (i, item) in tracks.iter().enumerate().skip(app.player.index) {
                if track_row(app, ui, i + 1, item, true) {
                    app.player.jump(i);
                }
            }
        });
    });
}

pub fn player_bar(app: &mut App, ctx: &mut Context) {
    let screen = ctx.screen;
    let left = SIDE + 36.0;
    let right = screen.max.x - 20.0;
    let width = (right - left).min(860.0);
    let area = rect(left + (right - left - width) / 2.0, screen.max.y - 88.0, width, 72.0);
    Panel::new("player", area).corner(Corner::Capsule).material(ctx.theme.thick).padding(0.0).show(ctx, |ui| {
        let (main, sub) = (ui.surface.text_color(), ui.surface.secondary_color());
        let on = |active: bool| if active { ACCENT } else { sub };
        let controls = Rect::from_min_size(area.min + vec2(18.0, 14.0), vec2(220.0, 44.0));
        ui.row_in_rect("transport", controls, |ui| {
            let shuffle = app.player.shuffle;
            if glyph_button(ui, Glyph::Shuffle, on(shuffle)) {
                app.player.shuffle = !shuffle;
            }
            if icon_button(ui, Icon::Backward, 18.0, main) {
                app.player.previous();
            }
            let icon = if app.player.playing { Icon::Pause } else { Icon::Play };
            if icon_button(ui, icon, 24.0, main) {
                app.player.toggle();
            }
            if icon_button(ui, Icon::Forward, 18.0, main) {
                app.player.next(false);
            }
            let repeat = app.player.repeat;
            if glyph_button(ui, Glyph::Repeat, on(repeat != Repeat::Off)) {
                app.player.repeat = match repeat {
                    Repeat::Off => Repeat::All,
                    Repeat::All => Repeat::One,
                    Repeat::One => Repeat::Off,
                };
            }
            if repeat == Repeat::One {
                ui.caption("1");
            }
        });
        let volume_width = if width > 700.0 { 110.0 } else { 0.0 };
        let info = area.min.x + 256.0;
        let room = area.max.x - info - volume_width - 110.0;
        let art = Rect::from_min_size(vec2(info, area.min.y + 13.0), vec2(46.0, 46.0));
        let current = app.player.current().cloned();
        cover(app, ui, current.as_ref().and_then(|c| c.art.as_deref()), art, 8.0);
        let title = current.as_ref().map_or("Aucune lecture", |c| c.title.as_str());
        let subtitle = if let Some(error) = &app.player.error {
            error.clone()
        } else if app.player.loading {
            "Chargement…".into()
        } else {
            current.as_ref().map(|c| c.subtitle.clone()).unwrap_or_default()
        };
        let x = info + 56.0;
        write(ui, vec2(x, area.min.y + 12.0), title, style(13.5, Weight::Semibold, room - 60.0), main);
        write(ui, vec2(x, area.min.y + 30.0), &subtitle, style(12.0, Weight::Regular, room - 60.0), sub);
        let duration = app.player.duration();
        let position = app.player.position();
        let bar = Rect::from_min_size(vec2(x, area.min.y + 54.0), vec2((room - 60.0).max(40.0), 4.0));
        let seek = ui.interact(ui.make_id("seek"), bar.expand2(vec2(0.0, 7.0)), Sense::Click);
        let fill = ui.surface.fill_color();
        ui.painter().fill(bar, Corner::Capsule, fill);
        if duration > 0.0 {
            let done = (position / duration).clamp(0.0, 1.0) as f32;
            let played = Rect::from_min_size(bar.min, vec2(bar.width() * done, 4.0));
            ui.painter().fill(played, Corner::Capsule, ACCENT);
            write(ui, vec2(bar.max.x + 8.0, bar.min.y - 7.0), &clock(position), style(11.0, Weight::Regular, 40.0), sub);
            if let (true, Some(pointer)) = (seek.clicked, seek.pointer) {
                let to = ((pointer.x - bar.min.x) / bar.width()).clamp(0.0, 1.0) as f64;
                app.player.seek(to * duration);
            }
        }
        let tail = Rect::from_min_size(vec2(area.max.x - volume_width - 72.0, area.min.y + 20.0), vec2(volume_width + 56.0, 32.0));
        ui.row_in_rect("tail", tail, |ui| {
            if glyph_button(ui, Glyph::Queue, on(app.queue_open)) {
                app.queue_open = !app.queue_open;
            }
            if volume_width > 0.0 {
                let mut volume = app.state.volume;
                if ui.add(Slider::new(&mut volume, 0.0..=1.0).width(volume_width)).changed {
                    app.state.volume = volume;
                    app.player.set_volume(volume);
                }
            }
        });
    });
}
