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

        // REST sources have no CDS model, so there is no projection to derive a
        // field mapping from — translate the API's snake_case fields ourselves.
        pipelines.on('PIPELINE.MAP', 'Shipments', (req) => {
            req.data.targetRecords = req.data.sourceRecords.map((r) => ({
                orderId:   r.order_id,
                status:    r.status_text,
                carrier:   r.carrier_name,
                updatedAt: r.updated_at,
            }))
        })

        return super.init()
    }
}
