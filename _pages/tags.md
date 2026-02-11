---
layout: page
title: Tags
description: Browse posts by topic.
permalink: /tags/
---

{% assign sorted_tags = site.tags | sort %}
{% for tag in sorted_tags %}
  <section class="tag-section" id="{{ tag[0] | slugify }}">
    <h2>#{{ tag[0] }}</h2>
    <ul class="archive-list">
      {% for post in tag[1] %}
        <li class="archive-item">
          <a href="{{ post.url | relative_url }}">{{ post.title }}</a>
          <span class="post-meta">{{ post.date | date: "%b %-d, %Y" }}</span>
        </li>
      {% endfor %}
    </ul>
  </section>
{% endfor %}
