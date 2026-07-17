import cds from '@sap/cds'

export default class CockpitAPI extends cds.ApplicationService {
    async init() {
        const cockpit = await cds.connect.to('SalesCockpit')
        const { Customers, CustomerNotes, SalesOrders } = cockpit.entities

        this.on('customerBrief', async (req) => {
            const { customerId } = req.data

            // 1. Live remote read — the delegate handler forwards this to Northwind.
            const customer = await cockpit
                .read(Customers, { customerId })
                .columns('customerId', 'companyName', 'city', 'country')
            if (!customer) return req.error(404, `No customer '${customerId}'`)

            // 2. Local read — the reps' own notes from SQLite.
            const notes = await cockpit
                .read(CustomerNotes)
                .columns('author', 'note')
                .where({ customer_customerId: customerId })

            // 3. Replicated read — a plain local table, kept in sync by the pipeline.
            const [orderStats] = await cockpit
                .read(SalesOrders)
                .columns('count(*) as orderCount', 'sum(freight) as totalFreight')
                .where({ customerId })

            return { customer, notes, orderStats }
        })

        return super.init()
    }
}
