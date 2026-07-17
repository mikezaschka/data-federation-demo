# data-federation-demo — the Sales Cockpit

Companion project for the two-part SAP Community blog series **"The Full Picture: Federating, Replicating, and Caching Remote Data in CAP"**:

- **[Part 1 — Concepts](https://community.sap.com/t5/technology-blog-posts-by-members/federating-replicating-and-caching-remote-data-in-cap-part-1/ba-p/14402349)** — terminology, what CAP provides out of the box, and how the plugins ([`cds-data-federation`](https://www.npmjs.com/package/cds-data-federation), [`cds-data-pipeline`](https://www.npmjs.com/package/cds-data-pipeline), [`cds-caching`](https://github.com/mikezaschka/cds-caching)) close the gaps.
- **[Part 2 — Hands-on walkthrough](https://community.sap.com/t5/technology-blog-posts-by-members/federating-replicating-and-caching-remote-data-in-cap-part-2/ba-p/14442604)** — builds this project step by step.

This repo contains the **final state** of the walkthrough. A condensed step-by-step guide to reach it lives in **[GUIDE.md](./GUIDE.md)** — the blog post has the full story.

## What's inside

| Folder | What it is | Port |
|---|---|---|
| [`sales-cockpit/`](./sales-cockpit/) | The consumer app: delegation, caching, replication, eventing, custom REST API, MCP | 4004 |
| [`fx-service/`](./fx-service/) | Native CAP provider: FX rates over OData **and HCQL**, with `RateChanged` eventing | 4005 |
| [`tracking-api/`](./tracking-api/) | Plain JSON-over-HTTP shipment API (no CAP, no CDS model) — the REST replication source | 4006 |
| [`requests.http`](./requests.http) | Every request from the blog post, ready for the VS Code REST Client | — |

The fourth data source is the public **Northwind OData V4** service at `services.odata.org` — no setup needed, but the app expects network access to it.

## Quick start

Requirements: Node.js ≥ 22, `@sap/cds` 10 (`@sap/cds-dk` installed globally).

```bash
# terminal 1 — the FX provider (CAP, OData + HCQL)
cd fx-service && npm install && npm run watch        # port 4005

# terminal 2 — the tracking API (plain Node, zero dependencies)
cd tracking-api && npm start                          # port 4006

# terminal 3 — the Sales Cockpit
cd sales-cockpit && npm install && cds watch          # port 4004
```

Then open [`requests.http`](./requests.http) and fire away, or visit the Pipeline Console at `http://localhost:4004/pipeline-console/index.html`.

## Reset between runs

```bash
rm -f sales-cockpit/*.sqlite fx-service/*.sqlite*    # wipe replicas, caches, tracker
```

## Links

- Documentation portal: https://mikezaschka.github.io/cds-data/
- `cds-data-federation`: https://www.npmjs.com/package/cds-data-federation
- `cds-data-pipeline`: https://www.npmjs.com/package/cds-data-pipeline
- `cds-caching`: https://github.com/mikezaschka/cds-caching
