use crate::protocol::{Emitter, Event, LyricLine, LyricWord, WeatherForecastDay, WeatherInterval};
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

fn is_generic_artist(artist: &str) -> bool {
    let lower = artist.trim().to_lowercase();
    lower.is_empty()
        || matches!(
            lower.as_str(),
            "unknown artist"
                | "firefox"
                | "chromium"
                | "chrome"
                | "brave"
                | "zen"
                | "vivaldi"
                | "opera"
                | "edge"
                | "vlc"
                | "mpv"
        )
}

fn clean_query(s: &str) -> String {
    let mut out = s.to_string();
    if let Some(pos) = out.to_lowercase().rfind(" - topic") {
        out.truncate(pos);
    }
    for (open, close) in [('(', ')'), ('[', ']')] {
        loop {
            let lower = out.to_lowercase();
            let Some(start) = lower.find(open) else { break };
            let Some(end_rel) = lower[start..].find(close) else { break };
            let inside = &lower[start + 1..start + end_rel];
            let noisy = [
                "feat.", "ft.", "official", "video", "audio", "remastered", "lyrics", "lyric",
                "remix", "version", "visualizer", "hd", "4k", "mv",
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
    if let Some(pipe) = out.find(" | ") {
        out.truncate(pipe);
    }
    out.trim().to_string()
}

fn resolve_title_and_artist(raw_title: &str, raw_artist: &str) -> (String, String) {
    let cleaned_artist = if is_generic_artist(raw_artist) {
        String::new()
    } else {
        clean_query(raw_artist)
    };

    let cleaned_title = clean_query(raw_title);

    if cleaned_artist.is_empty() {
        if let Some((left, right)) = cleaned_title.split_once(" - ") {
            let l = left.trim();
            let r = right.trim();
            if !l.is_empty() && !r.is_empty() {
                return (r.to_string(), l.to_string());
            }
        }
    }

    let final_title = match cleaned_title.find(" - ") {
        Some(dash) if !cleaned_artist.is_empty() => cleaned_title[..dash].trim().to_string(),
        _ => cleaned_title,
    };

    (final_title, cleaned_artist)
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

fn parse_timestamp(ts: &str) -> Option<f64> {
    let ts = ts.trim();
    let colon = ts.find(':')?;
    let mins = ts[..colon].parse::<f64>().ok()?;
    let rest = &ts[colon + 1..];

    let (secs_str, frac_str) = if let Some(dot) = rest.find('.') {
        (&rest[..dot], &rest[dot + 1..])
    } else if let Some(c2) = rest.find(':') {
        (&rest[..c2], &rest[c2 + 1..])
    } else {
        (rest, "0")
    };

    let secs = secs_str.parse::<f64>().ok()?;
    let frac = format!("0.{}", frac_str).parse::<f64>().ok()?;
    Some(mins * 60.0 + secs + frac)
}

/// Parses Enhanced LRC word tags (`<mm:ss.xx>word`) if present, returning (clean_text, words).
fn parse_elrc_words(raw_lyric: &str) -> (String, Vec<LyricWord>) {
    if !raw_lyric.contains('<') || !raw_lyric.contains('>') {
        return (raw_lyric.trim().to_string(), Vec::new());
    }

    let mut clean_parts: Vec<String> = Vec::new();
    let mut timed_chunks: Vec<(f64, String)> = Vec::new();
    let mut rest = raw_lyric;
    let mut saw_tag = false;

    while let Some(open) = rest.find('<') {
        let before = &rest[..open];
        if !before.trim().is_empty() && !saw_tag {
            clean_parts.push(before.trim().to_string());
        }
        let after_open = &rest[open + 1..];
        let Some(close) = after_open.find('>') else {
            break;
        };
        let ts_str = &after_open[..close];
        rest = &after_open[close + 1..];

        let next_open = rest.find('<').unwrap_or(rest.len());
        let chunk = &rest[..next_open];
        rest = &rest[next_open..];

        if let Some(t) = parse_timestamp(ts_str) {
            saw_tag = true;
            let trimmed = chunk.trim();
            if !trimmed.is_empty() {
                clean_parts.push(trimmed.to_string());
                timed_chunks.push((t, trimmed.to_string()));
            }
        }
    }

    if !saw_tag {
        return (raw_lyric.trim().to_string(), Vec::new());
    }

    let mut words = Vec::with_capacity(timed_chunks.len());
    for i in 0..timed_chunks.len() {
        let (start, ref text) = timed_chunks[i];
        let end = if i + 1 < timed_chunks.len() {
            timed_chunks[i + 1].0.max(start + 0.06)
        } else {
            start + 0.35
        };
        words.push(LyricWord {
            time: start,
            end,
            text: text.clone(),
        });
    }

    (clean_parts.join(" "), words)
}

fn parse_lrc(text: &str) -> Vec<LyricLine> {
    let mut parsed: Vec<LyricLine> = Vec::new();

    for raw_line in text.lines() {
        let mut cursor = raw_line.trim();
        let mut timestamps: Vec<f64> = Vec::new();

        while cursor.starts_with('[') {
            let Some(end) = cursor.find(']') else { break };
            let ts_str = &cursor[1..end];
            if let Some(t) = parse_timestamp(ts_str) {
                timestamps.push(t);
                cursor = cursor[end + 1..].trim_start();
            } else {
                break;
            }
        }

        if timestamps.is_empty() {
            continue;
        }

        let (clean_lyric, words) = parse_elrc_words(cursor);
        if clean_lyric.is_empty()
            || clean_lyric
                .chars()
                .all(|c| matches!(c, '*' | '~' | '♫' | '♪' | '-' | ' '))
        {
            continue;
        }

        for t in timestamps {
            parsed.push(LyricLine {
                time: t,
                end_time: None,
                lyric: clean_lyric.clone(),
                words: words.clone(),
            });
        }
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

    for i in 0..deduped.len() {
        let next_start = deduped.get(i + 1).map(|next| next.time);
        if let Some(next_t) = next_start {
            deduped[i].end_time = Some(next_t);
            if let Some(last_w) = deduped[i].words.last_mut() {
                if next_t > last_w.time {
                    last_w.end = next_t.min(last_w.time + 2.5);
                }
            }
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
            end_time: None,
            lyric: l.to_string(),
            words: Vec::new(),
        })
        .collect()
}

fn pick_best_lrclib_candidate<'a>(items: &'a [Value], duration: Option<f64>) -> Option<&'a Value> {
    let target_dur = duration.filter(|d| *d > 5.0);

    items.iter().max_by(|a, b| {
        let score = |it: &Value| -> f64 {
            let has_synced = it
                .get("syncedLyrics")
                .and_then(|v| v.as_str())
                .map(|s| !s.trim().is_empty())
                .unwrap_or(false);
            let has_plain = it
                .get("plainLyrics")
                .and_then(|v| v.as_str())
                .map(|s| !s.trim().is_empty())
                .unwrap_or(false);

            let mut s = if has_synced {
                1000.0
            } else if has_plain {
                100.0
            } else {
                0.0
            };

            if let (Some(td), Some(cand_dur)) = (target_dur, it.get("duration").and_then(|v| v.as_f64())) {
                let diff = (cand_dur - td).abs();
                if diff <= 2.5 {
                    s += 120.0 - diff * 10.0;
                } else if diff <= 8.0 {
                    s += 60.0 - diff * 4.0;
                } else {
                    s -= diff.min(80.0);
                }
            }
            s
        };

        score(a)
            .partial_cmp(&score(b))
            .unwrap_or(std::cmp::Ordering::Equal)
    })
}

pub fn fetch_lyrics_async(
    cache: Arc<WebCache>,
    emitter: Emitter,
    title: String,
    artist: String,
    duration: Option<f64>,
) {
    let (clean_t, clean_a) = resolve_title_and_artist(&title, &artist);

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
        status: "Searching synced lyrics...".to_string(),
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

        let mut synced = false;
        let mut lines = Vec::new();
        let mut status = "No lyrics found".to_string();

        // 2. Try LRCLIB exact-match endpoint when track + artist + duration are available
        if !clean_a.is_empty() {
            let mut get_url = format!(
                "https://lrclib.net/api/get?track_name={}&artist_name={}",
                url_encode(&clean_t),
                url_encode(&clean_a)
            );
            if let Some(d) = duration.filter(|v| *v > 5.0) {
                get_url.push_str(&format!("&duration={}", d.round() as i64));
            }

            if let Some(obj) = cache
                .agent
                .get(&get_url)
                .call()
                .ok()
                .and_then(|resp| resp.into_json::<Value>().ok())
            {
                if let Some(s) = obj.get("syncedLyrics").and_then(|v| v.as_str()) {
                    let parsed = parse_lrc(s);
                    if !parsed.is_empty() {
                        lines = parsed;
                        synced = true;
                        status.clear();
                    }
                }
            }
        }

        // 3. Fall back to LRCLIB search with duration-proximity scoring
        if lines.is_empty() {
            let query = if clean_a.is_empty() {
                clean_t.clone()
            } else {
                format!("{} {}", clean_t, clean_a)
            };
            let url = format!("https://lrclib.net/api/search?q={}", url_encode(&query));

            let mut result = cache
                .agent
                .get(&url)
                .call()
                .ok()
                .and_then(|resp| resp.into_json::<Value>().ok());

            let is_empty_arr = matches!(&result, Some(Value::Array(v)) if v.is_empty());
            if (result.is_none() || is_empty_arr) && !clean_a.is_empty() {
                let fallback_url = format!("https://lrclib.net/api/search?q={}", url_encode(&clean_t));
                result = cache
                    .agent
                    .get(&fallback_url)
                    .call()
                    .ok()
                    .and_then(|resp| resp.into_json::<Value>().ok());
            }

            if let Some(Value::Array(items)) = result {
                if let Some(best) = pick_best_lrclib_candidate(&items, duration) {
                    if let Some(s) = best
                        .get("syncedLyrics")
                        .and_then(|v| v.as_str())
                        .filter(|s| !s.trim().is_empty())
                    {
                        lines = parse_lrc(s);
                        if !lines.is_empty() {
                            synced = true;
                            status.clear();
                        }
                    } else if let Some(plain) = best
                        .get("plainLyrics")
                        .and_then(|v| v.as_str())
                        .filter(|s| !s.trim().is_empty())
                    {
                        lines = parse_plain(plain);
                        if !lines.is_empty() {
                            status.clear();
                        }
                    }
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
