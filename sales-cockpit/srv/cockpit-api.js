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
