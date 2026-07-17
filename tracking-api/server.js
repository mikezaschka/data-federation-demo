// tracking-api — a deliberately plain JSON-over-HTTP API. No CAP, no CDS model,
// no OData. Zero dependencies: `node server.js`.
//
//   GET /api/shipments?offset=0&limit=50[&modifiedSince=<ISO timestamp>]
//   → { "results": [ { order_id, status_text, carrier_name, updated_at }, ... ],
//       "totalCount": n }
const http = require('http')

const CARRIERS = ['DHL', 'UPS', 'FedEx', 'DB Schenker']
const STATUSES = ['registered', 'picked_up', 'in_transit', 'customs', 'out_for_delivery', 'delivered']

// Seed ~80 shipments for real Northwind order IDs (10248...)
const shipments = []
for (let orderId = 10248; orderId < 10328; orderId++) {
    shipments.push({
        order_id:     orderId,
        status_text:  STATUSES[Math.floor(Math.random() * (STATUSES.length - 1))],
        carrier_name: CARRIERS[orderId % CARRIERS.length],
        updated_at:   new Date(Date.now() - Math.random() * 7 * 864e5).toISOString(),
    })
}

// Every 20 seconds one random shipment advances a status and bumps its
// timestamp — food for the consumer's scheduled delta runs.
setInterval(() => {
    const s = shipments[Math.floor(Math.random() * shipments.length)]
    const next = Math.min(STATUSES.indexOf(s.status_text) + 1, STATUSES.length - 1)
    if (STATUSES[next] === s.status_text) return
    s.status_text = STATUSES[next]
    s.updated_at = new Date().toISOString()
    console.log(`[tracking-api] order ${s.order_id} → ${s.status_text}`)
}, 20000)

http.createServer((req, res) => {
    const url = new URL(req.url, 'http://localhost')
    if (url.pathname !== '/api/shipments') {
        res.writeHead(404, { 'content-type': 'application/json' })
        return res.end('{"error":"not found"}')
    }

    let results = shipments
    const since = url.searchParams.get('modifiedSince')
    if (since) results = results.filter((s) => s.updated_at > since)

    const offset = Number(url.searchParams.get('offset') ?? 0)
    const limit = Number(url.searchParams.get('limit') ?? 50)
    const page = results.slice(offset, offset + limit)

    res.writeHead(200, { 'content-type': 'application/json' })
    res.end(JSON.stringify({ results: page, totalCount: results.length }))
}).listen(4006, () =>
    console.log('[tracking-api] plain JSON API on http://localhost:4006/api/shipments'))
