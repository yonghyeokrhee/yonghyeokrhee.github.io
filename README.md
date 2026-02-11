# Mylog (GitHub Pages + Jekyll)

A `stdy.blog`-inspired blog scaffold built for a GitHub user site.

## 1) Create the GitHub repository

Create a repository named exactly:

`<your-github-username>.github.io`

## 2) Push this project

```bash
git init
git add .
git commit -m "Initial Jekyll blog scaffold"
git branch -M main
git remote add origin git@github.com:<your-github-username>/<your-github-username>.github.io.git
git push -u origin main
```

## 3) Configure GitHub Pages

On GitHub:

- `Settings` -> `Pages`
- `Build and deployment` -> `Source`: `Deploy from a branch`
- Branch: `main` / folder: `/ (root)`

Then your site will be served at:

`https://<your-github-username>.github.io`

## 4) Update placeholders

- `_config.yml`: set `url` to your GitHub Pages URL
- `_includes/footer.html`: replace `YOUR_GITHUB_USERNAME` in the GitHub link

## 5) Write posts

Add Markdown files in `_posts/` using this naming pattern:

`YYYY-MM-DD-your-title.md`

Use front matter fields like:

```yaml
---
layout: post
title: "Post title"
date: 2026-02-11 10:00:00 -0800
description: "One-line summary"
tags: [tag1, tag2]
category: "Notes"
cover: "/assets/images/cover-1.svg"
featured: false
---
```

## Local preview notes

This environment has Ruby `2.6.10`, while current `github-pages` dependency resolution pulls gems requiring Ruby `>= 3.0`, so local preview here failed.

If you want local preview on your machine, install Ruby 3.1+ and run:

```bash
bundle install
bundle exec jekyll serve
```
