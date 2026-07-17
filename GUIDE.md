# Step-by-step guide — building the Sales Cockpit

> Condensed instructions to rebuild this project from scratch. This repo contains the **final state**; the steps below document how to reach it.
>
> For the full story — the reasoning behind each step and what is standard CAP vs. what the plugins add — read the blog posts: [Part 1 — Concepts](https://community.sap.com/t5/technology-blog-posts-by-members/federating-replicating-and-caching-remote-data-in-cap-part-1/ba-p/14402349) · Part 2 — Walkthrough *(link follows)*.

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

Add a local `CustomerNotes` entity with an association to the (remote) `Customers`, plus the backlink `notes` on `Customers` — see [`srv/sales-cockpit.cds`](./sales-cockpit/srv/sales-cockpit.cds). Seed notes via [`db/data/SalesCockpit.CustomerNotes.csv`](./sales-cockpit/db/data/SalesCockpit.CustomerNotes.csv), then `cds deploy`.

Test cross-service `$expand` in both directions: requests 4–5.

## Step 4 — Cache

Both flavors, on two entities:

```bash
npm add cds-caching cds-data-pipeline
```

```jsonc
// package.json → cds.requires — datastore for the entity-cache snapshot tables
"data-federation-cache": { "kind": "sqlite" }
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

```jsonc
// package.json → cds.requires — tracker management API + console
"data-pipeline": { "management": { "reuse": { "api": true, "console": true } } }
```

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

Subscribe in [`srv/sales-cockpit.js`](./sales-cockpit/srv/sales-cockpit.js):

```js
messaging.on('FXService.RateChanged', async (msg) => {
    await pipelines.executeEvent('ExchangeRates', {
        event: { read: 'key', keys: { currency: msg.data.currency } },
    })
})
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

Map the API's snake_case fields with a `PIPELINE.MAP` hook in [`srv/sales-cockpit.js`](./sales-cockpit/srv/sales-cockpit.js). Test: requests 17–19.

## Step 9 — Pipeline Console

```
http://localhost:4004/pipeline-console/index.html
```

All three pipelines with runs, row counts, and wire protocol. Management API: requests 12–13.

## Step 10 — Custom REST endpoint

[`srv/cockpit-api.cds`](./sales-cockpit/srv/cockpit-api.cds) + [`srv/cockpit-api.js`](./sales-cockpit/srv/cockpit-api.js): a `@protocol: 'rest'` service whose `customerBrief` handler combines a live delegate read, a local read, and a replicated read. Test: request 16.

## Step 11 — Query it from `cds repl`

```bash
cds repl --run .
```

```js
> var cockpit = await cds.connect.to('SalesCockpit')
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
@mcp: 'agent'
service SalesCockpit { ... }
```

Point any MCP client at `http://localhost:4004/mcp/agent`.

## Reset between runs

```bash
rm -f sales-cockpit/*.sqlite fx-service/*.sqlite*
```
