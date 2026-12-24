use crate::protocol::{Emitter, Event, LyricLine, WeatherForecastDay, WeatherInterval};
use serde_json::Value;
use std::collections::HashMap;
use std::process::{Command as ProcCommand, Stdio};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

#[derive(Clone)]
struct CachedLyrics {
    synced: bool,
    status: String,
    lines: Vec<LyricLine>,
}

pub struct WebCache {
    lyrics: Mutex<HashMap<String, CachedLyrics>>,
    last_weather: Mutex<Option<(Instant, Event)>>,
    agent: ureq::Agent,
}

impl WebCache {
    pub fn new() -> Arc<Self> {
        let agent = ureq::AgentBuilder::new()
            .timeout_connect(Duration::from_secs(5))
            .timeout_read(Duration::from_secs(8))
            .user_agent("qs-shell-daemon/1.0")
            .build();
        Arc::new(Self {
            lyrics: Mutex::new(HashMap::new()),
            last_weather: Mutex::new(None),
            agent,
        })
    }
}

fn clean_query(s: &str) -> String {
    let mut out = s.to_string();
    // Strip parenthetical/bracketed tags like (Official Video), [Remastered], (feat. ...)
    for (open, close) in [('(', ')'), ('[', ']')] {
        loop {
            let lower = out.to_lowercase();
            let Some(start) = lower.find(open) else { break };
            let Some(end_rel) = lower[start..].find(close) else { break };
            let inside = &lower[start + 1..start + end_rel];
            let noisy = [
                "feat.", "ft.", "official", "video", "audio", "remastered", "lyrics", "remix",
                "version",
            ]
            .iter()
            .any(|k| inside.contains(k));
            if noisy {
                out.replace_range(start..=start + end_rel, "");
            } else {
                break;
            }
        }
    }
    if let Some(dash) = out.find(" - ") {
        out.truncate(dash);
    }
    out.trim().to_string()
}

fn url_encode(input: &str) -> String {
    let mut out = String::with_capacity(input.len() * 2);
    for b in input.bytes() {
        match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => {
                out.push(b as char);
            }
            b' ' => out.push_str("%20"),
            _ => out.push_str(&format!("%{:02X}", b)),
        }
    }
    out
}

fn parse_lrc(text: &str) -> Vec<LyricLine> {
    let mut parsed = Vec::new();
    for raw_line in text.lines() {
        let line = raw_line.trim();
        if !line.starts_with('[') {
            continue;
        }
        let Some(end) = line.find(']') else { continue };
        let ts = &line[1..end];
        let lyric = line[end + 1..].trim();
        if lyric.is_empty()
            || lyric
                .chars()
                .all(|c| matches!(c, '*' | '~' | '♫' | '♪' | '-' | ' '))
        {
            continue;
        }
        let Some(colon) = ts.find(':') else { continue };
        let Some(dot) = ts.find('.') else { continue };
        if dot <= colon {
            continue;
        }
        let Ok(mins) = ts[..colon].parse::<f64>() else { continue };
        let Ok(secs) = ts[colon + 1..dot].parse::<f64>() else { continue };
        let frac_str = &ts[dot + 1..];
        let Ok(frac_val) = format!("0.{}", frac_str).parse::<f64>() else { continue };
        let total = mins * 60.0 + secs + frac_val;
        parsed.push(LyricLine {
            time: total,
            lyric: lyric.to_string(),
        });
    }
    parsed.sort_by(|a, b| a.time.partial_cmp(&b.time).unwrap_or(std::cmp::Ordering::Equal));
    let mut deduped: Vec<LyricLine> = Vec::with_capacity(parsed.len());
    for item in parsed {
        if deduped
            .last()
            .map(|prev| (prev.time - item.time).abs() > 0.05)
            .unwrap_or(true)
        {
            deduped.push(item);
        }
    }
    deduped
}

fn parse_plain(text: &str) -> Vec<LyricLine> {
    text.lines()
        .map(|l| l.trim())
        .filter(|l| !l.is_empty())
        .map(|l| LyricLine {
            time: -1.0,
            lyric: l.to_string(),
        })
        .collect()
}

pub fn fetch_lyrics_async(cache: Arc<WebCache>, emitter: Emitter, title: String, artist: String) {
    let clean_t = clean_query(&title);
    let clean_a = if artist.is_empty() || artist == "Unknown Artist" {
        String::new()
    } else {
        clean_query(&artist)
    };

    if clean_t.is_empty() || clean_t == "No Media Playing" {
        emitter.emit(&Event::Lyrics {
            title,
            artist,
            loading: false,
            status: "No media playing".to_string(),
            synced: false,
            lines: Vec::new(),
        });
        return;
    }

    let key = format!("{}::{}", clean_t.to_lowercase(), clean_a.to_lowercase());
    if let Ok(guard) = cache.lyrics.lock() {
        if let Some(hit) = guard.get(&key) {
            emitter.emit(&Event::Lyrics {
                title,
                artist,
                loading: false,
                status: hit.status.clone(),
                synced: hit.synced,
                lines: hit.lines.clone(),
            });
            return;
        }
    }

    emitter.emit(&Event::Lyrics {
        title: title.clone(),
        artist: artist.clone(),
        loading: true,
        status: "Searching lyrics...".to_string(),
        synced: false,
        lines: Vec::new(),
    });

    thread::spawn(move || {
        // 1. Check embedded MPRIS metadata first
        if let Ok(out) = ProcCommand::new("playerctl")
            .args(["metadata", "--format", "{{xesam:comment}}\n{{mpris:lyrics}}"])
            .stderr(Stdio::null())
            .output()
        {
            let embedded = String::from_utf8_lossy(&out.stdout);
            let lines = parse_lrc(&embedded);
            if !lines.is_empty() {
                let entry = CachedLyrics {
                    synced: true,
                    status: String::new(),
                    lines: lines.clone(),
                };
                if let Ok(mut g) = cache.lyrics.lock() {
                    if g.len() > 64 {
                        g.clear();
                    }
                    g.insert(key, entry);
                }
                emitter.emit(&Event::Lyrics {
                    title,
                    artist,
                    loading: false,
                    status: String::new(),
                    synced: true,
                    lines,
                });
                return;
            }
        }

        // 2. Fetch from lrclib.net using native Rust TLS (zero `curl` forks!)
        let query = if clean_a.is_empty() {
            clean_t.clone()
        } else {
            format!("{} {}", clean_t, clean_a)
        };
        let url = format!("https://lrclib.net/api/search?q={}", url_encode(&query));

        let result = cache
            .agent
            .get(&url)
            .call()
            .ok()
            .and_then(|resp| resp.into_json::<Value>().ok());

        let mut synced = false;
        let mut lines = Vec::new();
        let mut status = "No lyrics found".to_string();

        if let Some(Value::Array(items)) = result {
            if let Some(best) = items.iter().find(|it| {
                it.get("syncedLyrics")
                    .and_then(|v| v.as_str())
                    .map(|s| !s.trim().is_empty())
                    .unwrap_or(false)
            }) {
                if let Some(s) = best.get("syncedLyrics").and_then(|v| v.as_str()) {
                    lines = parse_lrc(s);
                    if !lines.is_empty() {
                        synced = true;
                        status.clear();
                    }
                }
            } else if let Some(plain) = items
                .first()
                .and_then(|it| it.get("plainLyrics"))
                .and_then(|v| v.as_str())
            {
                lines = parse_plain(plain);
                if !lines.is_empty() {
                    status.clear();
                }
            }
        }

        let entry = CachedLyrics {
            synced,
            status: status.clone(),
            lines: lines.clone(),
        };
        if let Ok(mut g) = cache.lyrics.lock() {
            if g.len() > 64 {
                g.clear();
            }
            g.insert(key, entry);
        }

        emitter.emit(&Event::Lyrics {
            title,
            artist,
            loading: false,
            status,
            synced,
            lines,
        });
    });
}

fn weather_icon(desc: &str) -> String {
    let d = desc.to_lowercase();
    if d.contains("sun") || d.contains("clear") {
        "󰖙".to_string()
    } else if d.contains("rain") || d.contains("shower") || d.contains("drizzle") {
        "󰖗".to_string()
    } else if d.contains("thunder") || d.contains("storm") {
        "󰖓".to_string()
    } else if d.contains("snow") || d.contains("ice") || d.contains("flurry") {
        "󰖘".to_string()
    } else if d.contains("fog") || d.contains("mist") {
        "󰖑".to_string()
    } else if d.contains("cloud") || d.contains("overcast") {
        "󰖐".to_string()
    } else {
        "󰖕".to_string()
    }
}

fn weekday_from_ymd(y: i32, m: i32, d: i32) -> &'static str {
    // Sakamoto's algorithm (zero chrono dependency!)
    const T: [i32; 12] = [0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4];
    const NAMES: [&str; 7] = [
        "SUNDAY",
        "MONDAY",
        "TUESDAY",
        "WEDNESDAY",
        "THURSDAY",
        "FRIDAY",
        "SATURDAY",
    ];
    let y_adj = if m < 3 { y - 1 } else { y };
    let idx = (y_adj + y_adj / 4 - y_adj / 100 + y_adj / 400 + T[(m - 1).clamp(0, 11) as usize] + d)
        .rem_euclid(7) as usize;
    NAMES[idx]
}

pub fn fetch_weather_async(cache: Arc<WebCache>, emitter: Emitter, force: bool) {
    if !force {
        if let Ok(guard) = cache.last_weather.lock() {
            if let Some((ts, ref ev)) = *guard {
                if ts.elapsed() < Duration::from_secs(900) {
                    emitter.emit(ev);
                    return;
                }
            }
        }
    }

    thread::spawn(move || {
        let Ok(resp) = cache.agent.get("https://wttr.in/?format=j1").call() else {
            return;
        };
        let Ok(data) = resp.into_json::<Value>() else {
            return;
        };

        let city = data
            .pointer("/nearest_area/0/areaName/0/value")
            .and_then(|v| v.as_str())
            .unwrap_or("Local")
            .to_string();

        let temp_c = data
            .pointer("/current_condition/0/temp_C")
            .and_then(|v| v.as_str())
            .and_then(|s| s.parse::<f64>().ok())
            .unwrap_or(20.0);
        let feels_c = data
            .pointer("/current_condition/0/FeelsLikeC")
            .and_then(|v| v.as_str())
            .and_then(|s| s.parse::<f64>().ok())
            .unwrap_or(temp_c);
        let humidity = data
            .pointer("/current_condition/0/humidity")
            .and_then(|v| v.as_str())
            .and_then(|s| s.parse::<i32>().ok())
            .unwrap_or(60);
        let wind_kmh = data
            .pointer("/current_condition/0/windspeedKmph")
            .and_then(|v| v.as_str())
            .and_then(|s| s.parse::<f64>().ok())
            .unwrap_or(10.0);
        let condition = data
            .pointer("/current_condition/0/weatherDesc/0/value")
            .and_then(|v| v.as_str())
            .unwrap_or("Clear")
            .to_string();

        let times = [
            "00:00", "03:00", "06:00", "09:00", "12:00", "15:00", "18:00", "21:00",
        ];
        let mut forecasts = Vec::new();

        if let Some(days) = data.get("weather").and_then(|v| v.as_array()) {
            for day_obj in days.iter().take(3) {
                let date_str = day_obj.get("date").and_then(|v| v.as_str()).unwrap_or("");
                let parts: Vec<i32> = date_str
                    .split('-')
                    .filter_map(|p| p.parse::<i32>().ok())
                    .collect();
                let day_name = if parts.len() == 3 {
                    weekday_from_ymd(parts[0], parts[1], parts[2]).to_string()
                } else {
                    "TODAY".to_string()
                };

                let max_t = day_obj
                    .get("maxtempC")
                    .and_then(|v| v.as_str())
                    .and_then(|s| s.parse::<f64>().ok())
                    .unwrap_or(temp_c);

                let hourly = day_obj.get("hourly").and_then(|v| v.as_array());
                let mid_slice = hourly.and_then(|h| h.get(4).or_else(|| h.first()));

                let cond = mid_slice
                    .and_then(|s| s.pointer("/weatherDesc/0/value"))
                    .and_then(|v| v.as_str())
                    .unwrap_or("Clear")
                    .to_string();
                let wind_k = mid_slice
                    .and_then(|s| s.get("windspeedKmph"))
                    .and_then(|v| v.as_str())
                    .and_then(|s| s.parse::<f64>().ok())
                    .unwrap_or(15.0);
                let hum_v = mid_slice
                    .and_then(|s| s.get("humidity"))
                    .and_then(|v| v.as_str())
                    .and_then(|s| s.parse::<i32>().ok())
                    .unwrap_or(65);
                let rain_p = mid_slice
                    .and_then(|s| s.get("chanceofrain"))
                    .and_then(|v| v.as_str())
                    .and_then(|s| s.parse::<i32>().ok())
                    .unwrap_or(0);
                let fee_c = mid_slice
                    .and_then(|s| s.get("FeelsLikeC"))
                    .and_then(|v| v.as_str())
                    .and_then(|s| s.parse::<f64>().ok())
                    .unwrap_or(max_t);

                let mut intervals = Vec::with_capacity(8);
                for (h_idx, t_label) in times.iter().enumerate() {
                    let slice = hourly.and_then(|h| h.get(h_idx).or_else(|| h.first()));
                    let t_c = slice
                        .and_then(|s| s.get("tempC"))
                        .and_then(|v| v.as_str())
                        .and_then(|s| s.parse::<f64>().ok())
                        .unwrap_or(max_t);
                    let w_desc = slice
                        .and_then(|s| s.pointer("/weatherDesc/0/value"))
                        .and_then(|v| v.as_str())
                        .unwrap_or("Clear");
                    intervals.push(WeatherInterval {
                        time: (*t_label).to_string(),
                        temp_c: t_c,
                        icon: weather_icon(w_desc),
                        deg: (h_idx as i32) * 45,
                    });
                }

                forecasts.push(WeatherForecastDay {
                    day_name,
                    condition: cond,
                    temp_c: max_t,
                    wind_kmh: wind_k,
                    humidity: hum_v,
                    rain_prob: rain_p,
                    feels_c: fee_c,
                    intervals,
                });
            }
        }

        let ev = Event::Weather {
            city,
            temp_c,
            feels_c,
            humidity,
            wind_kmh,
            condition,
            forecasts,
        };
        if let Ok(mut guard) = cache.last_weather.lock() {
            *guard = Some((Instant::now(), ev.clone()));
        }
        emitter.emit(&ev);
    });
}
