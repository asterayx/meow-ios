//! Expand mihomo-style `include-all` / `include-all-proxies` on proxy groups.
//!
//! Upstream meow-rs (pinned) treats these differently from Clash Meta:
//!
//! - `include-all: true` → wire every **proxy-provider** (no inline proxies)
//! - `include-all-proxies: true` → add every inline proxy (no filter applied)
//! - Group-level `filter` / `exclude-filter` / `exclude-type` are ignored
//!
//! Real subscriptions (and our own harness YAML) use mihomo's meaning:
//!
//! - `include-all: true` → all inline proxies **and** all providers
//! - `include-all-proxies: true` → all inline proxies
//! - `include-all-providers: true` → all providers
//! - plus `filter` / `exclude-filter` / `exclude-type` on the result
//!
//! Without this rewrite, a group like:
//!
//! ```yaml
//! - name: 香港
//!   type: select
//!   include-all: true
//!   filter: "(?i)港|hk"
//! ```
//!
//! fails to load (`group has no valid proxies or providers`) when the
//! config has only an inline `proxies:` list. We expand the filtered
//! inline names into an explicit `proxies:` list before the engine sees
//! the YAML. Provider wiring stays on `include-all: true` when the
//! mihomo "include everything" form (or the providers-only alias) is set.
//!
//! Provider-side name filtering still needs an engine fix; this patch only
//! covers the inline-proxy half that real Stash/Clash subscriptions use.

use serde_yaml::{Mapping, Value};

/// Rewrite `proxy-groups` that use `include-all*` so meow-rs can load them.
pub(crate) fn expand_include_all(root: &mut Mapping) {
    let Some(proxies_val) = root.get(Value::String("proxies".into())) else {
        // No inline proxies — still may need to normalize include-all-providers.
        normalize_provider_flags_only(root);
        return;
    };
    let Some(proxy_seq) = proxies_val.as_sequence() else {
        normalize_provider_flags_only(root);
        return;
    };

    let catalog: Vec<(String, String)> = proxy_seq
        .iter()
        .filter_map(|entry| {
            let m = entry.as_mapping()?;
            let name = m
                .get(Value::String("name".into()))
                .and_then(Value::as_str)
                .map(str::to_string)?;
            let ty = m
                .get(Value::String("type".into()))
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_ascii_lowercase();
            Some((name, ty))
        })
        .collect();

    let groups_key = Value::String("proxy-groups".into());
    let Some(groups_val) = root.get_mut(&groups_key) else {
        return;
    };
    let Some(groups) = groups_val.as_sequence_mut() else {
        return;
    };

    for group_val in groups.iter_mut() {
        let Some(group) = group_val.as_mapping_mut() else {
            continue;
        };
        expand_one_group(group, &catalog);
    }
}

fn normalize_provider_flags_only(root: &mut Mapping) {
    let groups_key = Value::String("proxy-groups".into());
    let Some(groups_val) = root.get_mut(&groups_key) else {
        return;
    };
    let Some(groups) = groups_val.as_sequence_mut() else {
        return;
    };
    for group_val in groups.iter_mut() {
        let Some(group) = group_val.as_mapping_mut() else {
            continue;
        };
        let include_all = yaml_bool(group, "include-all");
        let include_all_providers = yaml_bool(group, "include-all-providers");
        if include_all || include_all_providers {
            group.insert(Value::String("include-all".into()), Value::Bool(true));
            group.remove(Value::String("include-all-providers".into()));
        }
    }
}

fn expand_one_group(group: &mut Mapping, catalog: &[(String, String)]) {
    let include_all = yaml_bool(group, "include-all");
    let include_all_proxies = yaml_bool(group, "include-all-proxies");
    let include_all_providers = yaml_bool(group, "include-all-providers");

    // Mihomo: include-all ≡ proxies + providers.
    let want_inline = include_all || include_all_proxies;
    let want_providers = include_all || include_all_providers;

    if !want_inline && !want_providers {
        return;
    }

    if want_inline {
        let filter = compile_opt_regex(group, "filter");
        let exclude_filter = compile_opt_regex(group, "exclude-filter");
        let exclude_types = parse_exclude_types(group);

        let mut names: Vec<String> = existing_proxy_names(group);
        let mut seen: std::collections::HashSet<String> = names.iter().cloned().collect();

        for (name, ty) in catalog {
            if let Some(re) = filter.as_ref() {
                if !re.is_match(name) {
                    continue;
                }
            }
            if let Some(re) = exclude_filter.as_ref() {
                if re.is_match(name) {
                    continue;
                }
            }
            if exclude_types.iter().any(|t| t == ty) {
                continue;
            }
            if seen.insert(name.clone()) {
                names.push(name.clone());
            }
        }

        let seq: Vec<Value> = names.into_iter().map(Value::String).collect();
        group.insert(Value::String("proxies".into()), Value::Sequence(seq));
        // Expanded — don't also ask the engine to dump the unfiltered catalog.
        group.remove(Value::String("include-all-proxies".into()));
    }

    if want_providers {
        group.insert(Value::String("include-all".into()), Value::Bool(true));
        group.remove(Value::String("include-all-providers".into()));
    } else {
        // include-all-proxies-only: clear include-all so we don't pull
        // every provider by accident.
        group.remove(Value::String("include-all".into()));
    }
}

fn yaml_bool(group: &Mapping, key: &str) -> bool {
    match group.get(Value::String(key.into())) {
        Some(Value::Bool(b)) => *b,
        Some(Value::String(s)) => matches!(
            s.as_str(),
            "true" | "True" | "TRUE" | "yes" | "Yes" | "YES" | "on" | "On" | "ON"
        ),
        _ => false,
    }
}

fn existing_proxy_names(group: &Mapping) -> Vec<String> {
    group
        .get(Value::String("proxies".into()))
        .and_then(Value::as_sequence)
        .map(|seq| {
            seq.iter()
                .filter_map(|v| v.as_str().map(str::to_string))
                .collect()
        })
        .unwrap_or_default()
}

fn compile_opt_regex(group: &Mapping, key: &str) -> Option<regex::Regex> {
    let pattern = group
        .get(Value::String(key.into()))
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())?;
    match regex::Regex::new(pattern) {
        Ok(re) => Some(re),
        Err(e) => {
            tracing::warn!("proxy-group {key} regex '{pattern}' is invalid ({e}); ignoring");
            None
        }
    }
}

/// `exclude-type` accepts a YAML string (`"ss|vmess"`) or a sequence
/// (`[direct, ss]`), matching meow-rs / mihomo.
fn parse_exclude_types(group: &Mapping) -> Vec<String> {
    let Some(val) = group.get(Value::String("exclude-type".into())) else {
        return Vec::new();
    };
    match val {
        Value::String(s) => s
            .split('|')
            .map(str::trim)
            .filter(|t| !t.is_empty())
            .map(|t| t.to_ascii_lowercase())
            .collect(),
        Value::Sequence(seq) => seq
            .iter()
            .filter_map(|v| v.as_str())
            .flat_map(|s| s.split('|'))
            .map(str::trim)
            .filter(|t| !t.is_empty())
            .map(|t| t.to_ascii_lowercase())
            .collect(),
        _ => Vec::new(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_yaml::Value;

    fn root_from(yaml: &str) -> Mapping {
        let doc: Value = serde_yaml::from_str(yaml).expect("yaml");
        doc.as_mapping().expect("root mapping").clone()
    }

    fn group_proxies(root: &Mapping, name: &str) -> Vec<String> {
        let groups = root
            .get(Value::String("proxy-groups".into()))
            .and_then(Value::as_sequence)
            .expect("proxy-groups");
        for g in groups {
            let m = g.as_mapping().expect("group map");
            if m.get(Value::String("name".into()))
                .and_then(Value::as_str)
                == Some(name)
            {
                return m
                    .get(Value::String("proxies".into()))
                    .and_then(Value::as_sequence)
                    .map(|seq| {
                        seq.iter()
                            .filter_map(|v| v.as_str().map(str::to_string))
                            .collect()
                    })
                    .unwrap_or_default();
            }
        }
        panic!("group {name} not found");
    }

    fn group_has_include_all(root: &Mapping, name: &str) -> bool {
        let groups = root
            .get(Value::String("proxy-groups".into()))
            .and_then(Value::as_sequence)
            .expect("proxy-groups");
        for g in groups {
            let m = g.as_mapping().expect("group map");
            if m.get(Value::String("name".into()))
                .and_then(Value::as_str)
                == Some(name)
            {
                return yaml_bool(m, "include-all");
            }
        }
        panic!("group {name} not found");
    }

    #[test]
    fn include_all_expands_filtered_inline_proxies() {
        let mut root = root_from(
            r#"
proxies:
  - {name: "🇭🇰 HK-1", type: ss, server: 1.1.1.1, port: 443}
  - {name: "🇯🇵 JP-1", type: ss, server: 1.1.1.2, port: 443}
  - {name: "HK Premium", type: vmess, server: 1.1.1.3, port: 443}
proxy-groups:
  - name: 香港
    type: select
    include-all: true
    exclude-type: [direct]
    filter: "(?i)港|hk"
"#,
        );
        expand_include_all(&mut root);
        let names = group_proxies(&root, "香港");
        assert_eq!(names, vec!["🇭🇰 HK-1".to_string(), "HK Premium".to_string()]);
        // include-all kept so providers (if any) still wire in.
        assert!(group_has_include_all(&root, "香港"));
    }

    #[test]
    fn include_all_proxies_does_not_set_provider_include_all() {
        let mut root = root_from(
            r#"
proxies:
  - {name: a, type: ss, server: 1.1.1.1, port: 1}
  - {name: b, type: trojan, server: 1.1.1.2, port: 1}
proxy-groups:
  - name: all
    type: select
    include-all-proxies: true
"#,
        );
        expand_include_all(&mut root);
        let names = group_proxies(&root, "all");
        assert_eq!(names, vec!["a".to_string(), "b".to_string()]);
        assert!(!group_has_include_all(&root, "all"));
    }

    #[test]
    fn exclude_filter_and_pipe_exclude_type() {
        let mut root = root_from(
            r#"
proxies:
  - {name: "ss-node", type: ss, server: 1.1.1.1, port: 1}
  - {name: "vmess-node", type: vmess, server: 1.1.1.2, port: 1}
  - {name: "ss-trial", type: ss, server: 1.1.1.3, port: 1}
proxy-groups:
  - name: filtered
    type: select
    include-all-proxies: true
    exclude-filter: "trial"
    exclude-type: "vmess|trojan"
"#,
        );
        expand_include_all(&mut root);
        assert_eq!(group_proxies(&root, "filtered"), vec!["ss-node".to_string()]);
    }

    #[test]
    fn merges_with_explicit_proxies_list() {
        let mut root = root_from(
            r#"
proxies:
  - {name: "hk-1", type: ss, server: 1.1.1.1, port: 1}
proxy-groups:
  - name: g
    type: select
    include-all: true
    filter: "hk"
    proxies: [DIRECT]
"#,
        );
        expand_include_all(&mut root);
        assert_eq!(
            group_proxies(&root, "g"),
            vec!["DIRECT".to_string(), "hk-1".to_string()]
        );
    }

    #[test]
    fn include_all_providers_alias_sets_include_all() {
        let mut root = root_from(
            r#"
proxy-groups:
  - name: from-providers
    type: select
    include-all-providers: true
"#,
        );
        expand_include_all(&mut root);
        assert!(group_has_include_all(&root, "from-providers"));
    }

    #[test]
    fn empty_inline_catalog_keeps_include_all_for_providers() {
        let mut root = root_from(
            r#"
proxies: []
proxy-groups:
  - name: g
    type: select
    include-all: true
"#,
        );
        expand_include_all(&mut root);
        assert!(group_has_include_all(&root, "g"));
        assert!(group_proxies(&root, "g").is_empty());
    }
}
