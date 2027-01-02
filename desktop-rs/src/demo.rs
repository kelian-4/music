use crate::catalog::{Item, Page, Shelf};
use crate::{App, View};
use rust_glass::Context;

fn art(ctx: &mut Context, app: &mut App, key: &str, seed: u32) {
    let side = 160u32;
    let tone = |n: u32| (60 + (seed * n) % 190) as f32;
    let (a, b) = ([tone(47), tone(89), tone(131)], [tone(151), tone(29), tone(71)]);
    let pixels = (0..side * side)
        .flat_map(|i| {
            let t = ((i % side) + (i / side)) as f32 / (2 * side) as f32;
            let mix = |c: usize| (a[c] + (b[c] - a[c]) * t) as u8;
            [mix(0), mix(1), mix(2), 255]
        })
        .collect();
    let id = ctx.add_image(side, side, pixels);
    app.images.insert(key, id);
}

pub fn fill(app: &mut App, ctx: &mut Context) {
    let names = ["Nuit claire", "Horizons", "Papier", "Marée haute", "Signal", "Les jardins", "Orbite", "Cendres"];
    let items: Vec<Item> = names
        .iter()
        .enumerate()
        .map(|(i, name)| {
            let key = format!("https://demo.invalid/{i}");
            art(ctx, app, &key, i as u32 * 37 + 11);
            Item {
                title: (*name).into(),
                subtitle: "Artiste de démonstration".into(),
                art: Some(key),
                video_id: Some(format!("demo{i}")),
                browse_id: None,
                duration: Some(format!("3:{:02}", 10 + i * 5)),
            }
        })
        .collect();
    let shelves = vec![
        Shelf { title: "Sélection pour toi".into(), items: items.clone() },
        Shelf { title: "Écoutés récemment".into(), items: items.iter().rev().cloned().collect() },
        Shelf { title: "Nouveautés".into(), items: items.clone() },
    ];
    for view in [View::Home, View::New, View::Podcasts] {
        app.feeds.insert(view.key(), shelves.clone());
    }
    app.pages.insert(
        "demo".into(),
        Page {
            title: "Nuit claire".into(),
            subtitle: "Artiste de démonstration • 2027".into(),
            art: items[0].art.clone(),
            tracks: items.clone(),
            shelves: Vec::new(),
        },
    );
    app.player.queue = items;
}
