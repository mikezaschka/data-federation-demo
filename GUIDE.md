# Step-by-step guide — building the Sales Cockpit

> Condensed instructions to rebuild this project from scratch. This repo contains the **final state**; the steps below document how to reach it.
>
> For the full story — the reasoning behind each step and what is standard CAP vs. what the plugins add — read the blog posts: [Part 1 — Concepts](https://community.sap.com/t5/technology-blog-posts-by-members/federating-replicating-and-caching-remote-data-in-cap-part-1/ba-p/14402349) · [Part 2 — Walkthrough](https://community.sap.com/t5/technology-blog-posts-by-members/federating-replicating-and-caching-remote-data-in-cap-part-2/ba-p/14442604).

**Prerequisites:** Node.js ≥ 22, `@sap/cds` 10, `@sap/cds-dk` globally, network access to `services.odata.org`. All test requests are in [`requests.http`](./requests.http).

## Step 0 — Scaffold

```bash
cds init sales-cockpit
cd sales-cockpit
cds add nodejs sqlite
cds watch          # → http://localhost:4004
```

## Step 1 — Import the remote service

```bash
curl -sL 'https://services.odata.org/V4/Northwind/Northwind.svc/$metadata' -o northwind-v4.edmx
cds import northwind-v4.edmx --as cds

npm add cds-data-federation
npm add @sap-cloud-sdk/http-client @sap-cloud-sdk/resilience @sap-cloud-sdk/connectivity
```

```jsonc
// package.json → cds.requires
"northwind_v4": {
  "kind": "odata",
  "model": "srv/external/northwind-v4",
  "credentials": { "url": "https://services.odata.org/V4/Northwind/Northwind.svc" }
}
```

## Step 2 — Delegate

Expose remote entities as annotated projections — no handlers ([`srv/sales-cockpit.cds`](./sales-cockpit/srv/sales-cockpit.cds)):

```cds
using { northwind_v4 as northwind } from './external/northwind-v4';

service SalesCockpit {
    @federation.delegate
    entity Customers as projection on northwind.Customers {
        CustomerID  as customerId,
        CompanyName as companyName,
        ContactName as contactName,
        City        as city,
        Country     as country
    };

    @federation.delegate
    entity GermanCustomers as projection on northwind.Customers {
        CustomerID as ID, CompanyName as companyName, ContactName as contactName,
        City as city, Country as country,
    } where Country = 'Germany';
}
```

Test: requests 1–3 in `requests.http`.

## Step 3 — Blend local and remote

Add a local `CustomerNotes` entity with an association to the (remote) `Customers`, plus the backlink `notes` on `Customers` ([`srv/sales-cockpit.cds`](./sales-cockpit/srv/sales-cockpit.cds)):

```cds
// Local entity
entity CustomerNotes {
    key ID        : UUID;
        customer  : Association to SalesCockpit.Customers; // → Northwind V4 (remote)
        author    : String(100);
        note      : String(500);
        createdAt : Timestamp;
}

@federation.delegate
entity Customers as projection on northwind.Customers {
    CustomerID  as customerId,
    CompanyName as companyName,
    ContactName as contactName,
    City        as city,
    Country     as country,
    // backlink: local notes for a remote customer
    notes : Association to many SalesCockpit.CustomerNotes on notes.customer = $self
};
```

Seed notes from [`db/data/SalesCockpit.CustomerNotes.csv`](https://github.com/mikezaschka/data-federation-demo/blob/main/sales-cockpit/db/data/SalesCockpit.CustomerNotes.csv) (grab it from GitHub).

> **Note:** With the default in-memory SQLite DB, `cds watch` reloads on every model change and the DB is wiped — CSV seed data is re-applied automatically, so no `cds deploy` is needed. Persist to a file only if you want data to survive reloads:
>
> ```jsonc
> // package.json → cds.requires
> "db": { "kind": "sqlite", "credentials": { "url": "db.sqlite" } }
> ```
>
> Then run `cds deploy` once — and again after every change to [`srv/sales-cockpit.cds`](./sales-cockpit/srv/sales-cockpit.cds).

Test cross-service `$expand` in both directions: requests 4–5.

## Step 4 — Cache

Both flavors, on two entities:

```bash
npm add cds-caching cds-data-pipeline
```

```jsonc
// package.json → cds.requires — datastore for the entity-cache snapshot tables
"data-federation-cache": { "kind": "sqlite" }

// required before using the entity-cache strategy (also enables the pipeline management API + console)
"data-pipeline": { "management": { "reuse": { "api": true, "console": true } } }
```

```cds
// Response cache (cds-caching): identical queries served from cache within the TTL
@federation.delegate: { cache: { strategy: 'response', ttl: 60000 } }
entity Suppliers as projection on northwind.Suppliers {
    SupplierID as supplierId, CompanyName as companyName, City as city, Country as country
};

// Entity cache (pipeline snapshot): ANY query served locally within the TTL
@federation.delegate: { cache: { strategy: 'entity', ttl: 5000 } }
entity Products as projection on northwind.Products;
```

Test: requests 6–7b.

## Step 5 — Replicate

```cds
@federation.replicate: { preload: true, schedule: 30000 }
entity SalesOrders as projection on northwind.Orders {
    OrderID as orderId, OrderDate as orderDate, Freight as freight,
    ShipCountry as shipCountry, CustomerID as customerId,
    notes : Association to many SalesCockpit.CustomerNotes
                on notes.customer.customerId = $self.customerId
};
```

Test aggregation + local join: requests 8–9.

## Step 6 — Native CAP provider over HCQL

The [`fx-service/`](./fx-service/) provider is pre-built. Consume its exported API package and replicate in delta mode:

```bash
npm add ../fx-service/apis/fx-service
```

```cds
using { FXService as fx } from 'data-federation-demo-fx-api';

@federation.replicate: {
    schedule: 60000, preload: true,
    mode: 'delta', delta: { field: 'modifiedAt' }
}
entity ExchangeRates as projection on fx.ExchangeRates { currency, base, rate, modifiedAt };

entity FreightByCountryEUR as
    select from SalesOrders as o cross join ExchangeRates as fx {
        o.shipCountry as country, sum(o.freight * fx.rate) as freightEUR
    } where fx.currency = 'USD' and fx.base = 'EUR' group by o.shipCountry;
```

```jsonc
// package.json → cds.requires
"FXService": { "kind": "hcql", "credentials": { "url": "http://localhost:4005/hcql/fx" } }
```

Run the provider separately: `cd fx-service && npm run watch` (port 4005). Test: requests 10–11. The pipeline log shows `via hcql`.

## Step 7 — Delta run + event-driven refresh

Delta in isolation: fire request 14 (`updateRate`, silent) and watch the next scheduled run fetch exactly one row.

Then make it instant. Add messaging to **both** apps:

```jsonc
"messaging": { "kind": "file-based-messaging" }
```

Subscribe in [`srv/sales-cockpit.js`](./sales-cockpit/srv/sales-cockpit.js) (create the file):

```js
import cds from '@sap/cds'

export default class SalesCockpit extends cds.ApplicationService {
    async init() {
        // Event-driven refresh: when the FX service announces a changed rate,
        // run a targeted single-record micro-run on the ExchangeRates pipeline
        // instead of waiting for the next scheduled sync.
        const messaging = await cds.connect.to('messaging')
        const pipelines = await cds.connect.to('data-pipeline')

        messaging.on('FXService.RateChanged', async (msg) => {
            const { currency } = msg.data
            await pipelines.executeEvent('ExchangeRates', {
                event: { read: 'key', keys: { currency } },
            })
        })

        return super.init()
    }
}
```

Test: request 15b (`updateRateAndNotify`) → the record lands in seconds, tracked as `trigger: event`.

## Step 8 — Plain REST source

Start the tracking API: `cd tracking-api && npm start` (port 4006, zero dependencies).

```jsonc
// package.json → cds.requires
"TrackingAPI": { "kind": "rest", "credentials": { "url": "http://localhost:4006" } }
```

```cds
@federation.replicate: {
    source: 'TrackingAPI', schedule: 30000, preload: true,
    mode: 'delta', delta: { field: 'updatedAt' },
    rest: {
        path: '/api/shipments',
        pagination: { type: 'offset', pageSize: 50 },
        deltaParam: 'modifiedSince',
        dataPath: 'results'
    }
}
entity Shipments {
    key orderId : Integer;
        status : String(20); carrier : String(40); updatedAt : Timestamp;
}
```

Also add a `shipment` association on the existing `SalesOrders` projection (needed for request 18's `$expand=shipment`):

```cds
entity SalesOrders as projection on northwind.Orders {
    OrderID as orderId, OrderDate as orderDate, Freight as freight,
    ShipCountry as shipCountry, CustomerID as customerId,
    notes : Association to many SalesCockpit.CustomerNotes
                on notes.customer.customerId = $self.customerId,
    shipment : Association to one SalesCockpit.Shipments
                on shipment.orderId = $self.orderId
};
```

Add a `PIPELINE.MAP` hook in [`srv/sales-cockpit.js`](./sales-cockpit/srv/sales-cockpit.js) — REST sources have no CDS model, so map the API's snake_case fields yourself (inside `init()`, after the messaging subscription):

```js
// REST sources have no CDS model — map snake_case → entity fields.
// Use `before` (not `on`): the default MAP router does not call next().
pipelines.before('PIPELINE.MAP', 'Shipments', (req) => {
    req.data.sourceRecords = req.data.sourceRecords.map((r) => ({
        orderId:   r.order_id,
        status:    r.status_text,
        carrier:   r.carrier_name,
        updatedAt: r.updated_at,
    }))
})
```

Test: requests 17–19. After changing the mapper, re-run with `mode: 'full'` (request 13, name `Shipments`) so existing null rows are replaced.

## Step 9 — Pipeline Console

```
http://localhost:4004/pipeline-console/index.html
```

All three pipelines with runs, row counts, and wire protocol. Management API: requests 12–13.

## Step 10 — Custom REST endpoint

Create [`srv/cockpit-api.cds`](./sales-cockpit/srv/cockpit-api.cds) — a `@protocol: 'rest'` service whose `customerBrief` function combines a live delegate + local notes expand with a replicated aggregate:

```cds
using { SalesCockpit } from './sales-cockpit';

// A plain REST API on top of the federated service — for consumers that
// don't speak OData (mobile apps, scripts, other systems).
@protocol: 'rest'
service CockpitAPI @(path: '/api') {

    type CustomerInfo {
        customerId  : String;
        companyName : String;
        city        : String;
        country     : String;
    }

    type NoteInfo {
        author : String;
        note   : String;
    }

    type OrderStats {
        orderCount   : Integer;
        totalFreight : Decimal(15, 2);
    }

    type CustomerBrief {
        customer   : CustomerInfo;
        notes      : many NoteInfo;
        orderStats : OrderStats;
    }

    function customerBrief(customerId : String) returns CustomerBrief;
}
```

And [`srv/cockpit-api.js`](./sales-cockpit/srv/cockpit-api.js):

```js
import cds from '@sap/cds'

export default class CockpitAPI extends cds.ApplicationService {
    async init() {
        const cockpit = await cds.connect.to('SalesCockpit')

        this.on('customerBrief', async (req) => {
            const { customerId } = req.data

            // 1+2. Live remote customer + local notes via association expand.
            const [customer] = await cockpit.read`
                Customers {
                    customerId, companyName, city, country,
                    notes { author, note }
                }
            `.where`customerId = ${customerId}`
            if (!customer) return req.error(404, `No customer '${customerId}'`)

            // 3. Replicated read — a plain local table, kept in sync by the pipeline.
            const [orderStats] = await cockpit.read`
                SalesOrders {
                    count(*) as orderCount,
                    sum(freight) as totalFreight
                }
            `.where`customerId = ${customerId}`

            return {
                customer: {
                    customerId: customer.customerId,
                    companyName: customer.companyName,
                    city: customer.city,
                    country: customer.country,
                },
                notes: customer.notes,
                orderStats,
            }
        })

        return super.init()
    }
}
```

Test: request 16.

## Step 11 — Query it from `cds repl`

```bash
cds repl --run .
```

```js
> const cockpit = await cds.connect.to('SalesCockpit')
> await cockpit.read('Customers').where({ country: 'Germany' })   // live remote call
> await cockpit.read('Products').where('UnitPrice >', 50)         // entity cache
> await cockpit.read('SalesOrders')
    .columns('shipCountry', 'sum(freight) as totalFreight').groupBy('shipCountry')  // local table
```

## Step 12 (optional) — MCP

```bash
npm add @cap-js/mcp
```

```cds
@odata @mcp: 'agent'
service SalesCockpit { ... }
```

Point any MCP client at `http://localhost:4004/mcp/agent`. Example questions:

- Which German customers do we have, and what notes exist for Alfreds Futterkiste?
- Which products cost more than 50, and which suppliers are in Germany?
- What is total freight by ship country, and the same totals in EUR?
- Which sales orders are still not delivered, and what is their carrier?
- What is the current USD→EUR exchange rate?

## Reset between runs

```bash
rm -f sales-cockpit/*.sqlite fx-service/*.sqlite*
```
