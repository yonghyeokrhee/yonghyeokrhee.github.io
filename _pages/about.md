---
layout: page
title: About
description: Yong Hyeok Rhee — AI/ML engineer and technical lead working across recommendation systems, AWS data infrastructure, and AI agents.
permalink: /about/
---

I'm **Yong Hyeok Rhee**, an AI/ML engineer with experience building recommendation services and the AWS data systems behind them. My current work explores how to make AI agents useful in day-to-day operations: clear responsibilities, persistent state, reliable handoffs, and recovery when a workflow breaks.

## What I build

I work across the path from data to a running service: customer modeling and personalization, ML deployment, data pipelines, and operational tooling. I write about decisions I have made, systems I have operated, and experiments I can inspect and reproduce.

## Selected experience

### Recommendation systems and MLOps

As a technical lead in early 2023, I worked with a team to build and operate a factorization-machine recommendation service and AWS SageMaker-based MLOps. That work connected model development to a feature used in the product. I wrote about both the work and its limitations in my [2023 retrospective]({% post_url 2024-01-18-velog-154cff65 %}).

### AWS data infrastructure

My experience includes working at an AWS Partner and designing S3/Athena data lakes. It also includes the less visible operational work: investigating partition growth, comparing Hive and Iceberg queries, and integrating table formats with Glue Spark. My [Hive-to-Iceberg investigation]({% post_url 2024-12-08-velog-cab1a04e %}) documents those decisions and tests.

I've also written up [debugging private certificates in a local AWS Glue environment]({% post_url 2024-11-21-velog-b938d700 %}), across Docker, Java trust stores, and Spark configuration.

### Applied customer modeling

I have worked on customer segmentation and churn analysis, including an RFM approach developed for a subscriber retention project. The [published walkthrough]({% post_url 2023-12-18-velog-12f72a82 %}) uses public data and an accompanying notebook to explore how modeling can inform customer decisions.

## What I work on now

I'm applying that ML and infrastructure background to production AI agents. Recent work includes **Meta-Coordinator**, a reusable OpenClaw operations-triage workspace published as a GitHub template and ClawHub skill, and **Shorts Factory**, a personal multi-agent experiment connecting content production, analytics, and recovery.

The engineering questions are familiar: how to preserve state, make ownership explicit, observe failures, and keep the next action clear. These projects let me work through those questions in systems I can run and inspect.

## Selected writing and projects

<ul>
{% for work in site.data.featured %}
  {% assign post = site.posts | where: "slug", work.slug | first %}
  {% if post %}
    <li><a href="{{ post.url | relative_url }}">{{ work.title }}</a>{% if work.project_url %} · <a href="{{ work.project_url }}">{{ work.project_label }}</a>{% endif %}</li>
  {% endif %}
{% endfor %}
</ul>

## Community

I've participated in the PAP data community and the [글또 technical writing community]({% post_url 2023-11-14-velog-0d776afd %}). This site continues that practice of sharing first-hand engineering notes. The [archive]({{ '/archive/' | relative_url }}) also keeps my older learning notes, retrospectives, and personal essays.

## Contact

Find my code on [GitHub]({{ site.author.github }}) or connect with me on [LinkedIn]({{ site.author.linkedin }}).
