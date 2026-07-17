const cds = require('@sap/cds')

module.exports = class FXService extends cds.ApplicationService {
    init() {
        const { ExchangeRates } = this.entities

        const updateRate = async (req) => {
            const { currency, rate } = req.data

            const affected = await UPDATE(ExchangeRates, currency)
                .with({ rate, modifiedAt: new Date().toISOString() })
            if (!affected) return req.error(404, `No rate found for currency '${currency}'`)

            return SELECT.one.from(ExchangeRates).where({ currency })
        }

        // Silent update: `modifiedAt` is bumped, so the consumer's next
        // scheduled delta run will pick this row up — eventually.
        this.on('updateRate', updateRate)

        // Update + notify: same update, followed by a declared CDS event —
        // published to messaging, so consumers can react immediately.
        this.on('updateRateAndNotify', async (req) => {
            const result = await updateRate(req)
            if (result) await this.emit('RateChanged', { currency: result.currency, rate: result.rate })
            return result
        })

        return super.init()
    }
}
