# Yong Hyeok Rhee — Production AI Systems

A personal engineering site built with Jekyll and the `github-pages` gem. The theme uses local Liquid templates and one CSS file; there is no external theme or JavaScript build step.

## Build and preview

Use Ruby 3.3 and a current Bundler. On macOS with Homebrew Ruby:

```bash
export PATH="/opt/homebrew/opt/ruby@3.3/bin:$PATH"
export BUNDLE_VERSION=system
export BUNDLE_FROZEN=true
bundle config set --local path vendor/bundle
bundle install
bundle exec jekyll build
python3 -m http.server 4001 --bind 127.0.0.1 --directory _site
```

Open `http://localhost:4001`. Rebuild after edits, or run `bundle exec jekyll build --watch` in a second terminal. This preview serves Jekyll’s generated output without adding dependencies: the legacy `jekyll serve` command requires WEBrick, which is absent from this lockfile on modern Ruby.

For a production build:

```bash
JEKYLL_ENV=production bundle exec jekyll build
```

Dependency versions remain in `Gemfile.lock`. `BUNDLE_VERSION=system` avoids switching to the legacy Bundler recorded in that file. Local gems, Bundler settings, and generated output are ignored by Git.

## GitHub Pages deployment

The workflow is unchanged: GitHub Pages builds `main` from the repository root using its standard Jekyll build. No custom Action, hosting service, or framework migration is needed.

## Maintain the homepage

- `_data/featured.yml`: the ordered selection of four featured articles. Each entry points to an existing post's `slug`; Jekyll supplies the URL. Edit the title, summary, optional project link, or related experiment here. The About page reuses the selection.
- `_includes/hero.html` and `_config.yml`: professional positioning and profile links.
- `_layouts/home.html`: sections, four recent posts, topic links, and About preview.
- `_pages/about.md`: professional summary and links to its evidence.
- `assets/css/main.css`: the existing theme and responsive homepage styles.

Featured copy describes what each article demonstrates. The longer Hive/Iceberg investigation is the primary data-systems feature; the short concurrent-writer log is a related experiment. Public-data modeling and personal agent experiments are identified as such.

## Posts and archives

Continue adding Markdown under `_posts/` with the existing front matter:

```yaml
---
layout: post
title: "Post title"
date: 2026-09-08 10:00:00 +0900
description: "One-line summary"
tags: [agent, automation]
category: "AI"
---
```

Every post appears at `/archive/` and in `/tags/`. Historical `featured` fields are retained; homepage curation is controlled only by `_data/featured.yml`.

Keep the existing permalink and `America/Los_Angeles` timezone: changing them can shift date-based URLs. Link to posts with Jekyll's `post_url` tag using the source filename, or `post.url | relative_url` in Liquid; do not infer published dates from filenames.

## Content evidence

The About page links to first-hand sources for technical leadership, recommendation/MLOps work, AWS data systems, and customer modeling. It does not infer employers from interview posts or claim enterprise adoption for personal experiments. The LinkedIn URL is corroborated by the profile's links to this blog and the `yonghyeokrhee` GitHub account.
