---
layout: page
title: Archive
description: All posts, newest first.
permalink: /archive/
---

<ul class="archive-list">
  {% for post in site.posts %}
    <li class="archive-item">
      <a href="{{ post.url | relative_url }}">{{ post.title }}</a>
      <span class="post-meta">{{ post.date | date: "%B %-d, %Y" }}</span>
    </li>
  {% endfor %}
</ul>
