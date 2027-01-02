// Offline rendering test for the three actual app pages. The phone and its
// ViceGarage responses are simulated. No game, account or network is used.
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { createRequire } from 'node:module'
import { resolve } from 'node:path'

const requireFrom = createRequire(resolve(process.argv[2] ?? 'build/luau-qa', 'package.json'))
const { chromium } = requireFrom('playwright')
const browser = await chromium.launch({ executablePath: process.env.VICEFIX_QA_CHROMIUM || undefined })

async function test(name, introduced = true) {
    const page = await browser.newPage({ viewport: { width: 390, height: 780 } })
    const errors = []
    page.on('pageerror', e => errors.push(e.message))
    page.setDefaultTimeout(5500)
    const source = readFileSync('src/phone/apps/' + name + '/index.html', 'utf8')
    await page.route('**/*', request => request.request().isNavigationRequest()
        ? request.fulfill({ contentType: 'text/html', body: source })
        : request.fulfill({ status: 204 }))
    await page.addInitScript(llc => {
        window.inputs = []
        window.statusCount = 0
        window.readCount = 0
        window.phone = {
            on() {},
            log(msg) { if (String(msg).startsWith('render:')) throw Error(msg) },
            async call(op, ...args) {
                if (op.endsWith('.vg_press')) inputs.push(args)
                if (op.includes('.vg_')) {
                    if (op.endsWith('.vg_state')) {
                        ++window.readCount
                        if (args[0] === 'summary') {
                            window.summary = true
                            return { count: 1 }
                        }
                        if (window.holdRead) {
                            window.holdRead = false
                            return new Promise(resolve => { window.release = () => resolve({ count: 0, sections: [] }) })
                        }
                    }
                    return { count: 1, sections: [{
                        title: 'Boat Docks', mod: 'ViceGarageBoats', page: 'pier', rows: [
                            { label: 'Hours', key: '', index: 0, help: 'Open all week' },
                            { label: 'Expand', key: 'enter', index: 1, ask: 'Proceed with expansion?' },
                            { label: 'Size +', key: 'right', index: 2, value: 4 }
                        ]
                    }] }
                }
                if (op === 'ssr.status') ++window.statusCount
                return { open: true, llc, bank: 2500, props: [], facilities: [], hotels: [],
                    enclosures: [], fleet: [], lots: [], cars: [], messages: [], spending: [],
                    notes: [], car_fields: [], showrooms: [] }
            }
        }
    }, introduced)

    const marine = name === 'leonida-marine'
    const row = label => page.getByText(label, { exact: true }).filter({ visible: true }).first()
    const inputs = () => page.evaluate(() => window.inputs)
    const start = marine ? 'marinas' : introduced ? 'home' : 'vg'
    await page.goto('https://vicefix.invalid/app#' + start)
    if (!introduced) {
        await page.waitForFunction(() => window.statusCount >= 2 && window.readCount >= 1)
        assert(await page.locator('#s-closed').isVisible())
        assert(await page.locator('#s-vg').isHidden())
    } else {
        if (!marine) {
            await page.waitForFunction(() => window.summary)
            await page.locator('#to-vg').click()
            await row('Boat Docks').click()
            // Resolve a stale list response after a more recent press.
            await page.evaluate(() => { window.holdRead = true; void refreshVg() })
            await page.waitForFunction(() => window.release)
        }
        // Info-only rows may be disabled. A DOM click should never dispatch.
        await row('Hours').evaluate(e => e.click())
        assert.deepEqual(await inputs(), [])
        await row('Expand').click()
        await page.locator('#sheet[open]').waitFor()
        assert.deepEqual(await inputs(), [])
        await page.locator('#sh-no').click()
        assert.deepEqual(await inputs(), [])
        await row('Expand').click()
        await page.locator('#sh-yes').click()
        assert.deepEqual(await inputs(), [['ViceGarageBoats', 1, 'enter', 'pier', 'Expand', 'Proceed with expansion?']])
        if (!marine) await page.evaluate(() => window.release())
        await row('Size +').click()
        assert.deepEqual((await inputs())[1], ['ViceGarageBoats', 2, 'right', 'pier', 'Size +', ''])
        if (name === 'sunshine-patch') {
            const count = await page.evaluate(() => window.statusCount)
            await page.waitForFunction(n => window.statusCount > n, count)
            assert.equal(await page.locator('#bar-title').textContent(), 'Boat Docks')
            assert(await row('Hours').isVisible())
        }
    }
    assert.deepEqual(errors, [])
    await page.close()
    console.log('PASS', name, introduced ? 'module actions' : 'closed screen')
}

async function testRealty() {
    const page = await browser.newPage({ viewport: { width: 390, height: 780 } })
    const errors = []
    page.on('pageerror', e => errors.push(e.message))
    page.setDefaultTimeout(5500)
    const source = readFileSync('src/phone/apps/leonida-realty/index.html', 'utf8')
    await page.route('**/*', request => request.request().isNavigationRequest()
        ? request.fulfill({ contentType: 'text/html', body: source })
        : request.fulfill({ status: 204 }))
    await page.addInitScript(() => {
        window.bought = []
        let owned = false
        window.phone = {
            on() {},
            close() {},
            async call(op, ...args) {
                if (op === 'realty.buy_property') { owned = true; window.bought.push(args) }
                return {
                    bank: owned ? 85000 : 120000, px: 0, py: 0, lang: 'en',
                    props: [{
                        id: 'p_keys_bungalow', name: 'Keys Creek Bungalow', area: 'Leonida Keys',
                        kind_label: 'Starter Cottage', price: 35000, garage_spots: 2, has_yard: true,
                        owned, is_main: owned, tile: 'keys_bungalow', x: 100, y: 200, desc: 'Waterfront starter home.'
                    }],
                    hotels: [{ id: 'h_y', name: 'Y Hotel', area: 'Vice Beach', rate: 850, nights: 0, npc_name: 'Sofia', amenities: 'Suite & Bar', x: 50, y: 60 }],
                    enclosures: [{ id: 'enc_panther', name: 'Panther Habitat', price: 18000, built: false, desc: 'Reinforced yard sanctuary.' }],
                }
            }
        }
    })
    await page.goto('https://vicefix.invalid/app#home')
    await page.locator('#to-homes').click()
    await page.getByText('Keys Creek Bungalow', { exact: true }).first().click()
    await page.getByText('Buy Property · $35,000', { exact: true }).click()
    await page.locator('#sheet[open]').waitFor()
    await page.locator('#sh-yes').click()
    assert.deepEqual(await page.evaluate(() => window.bought), [['p_keys_bungalow']])
    assert.deepEqual(errors, [])
    await page.close()
    console.log('PASS leonida-realty direct property purchase')
}

async function testVehicleApp(name, domain, catId, catBtnId) {
    const page = await browser.newPage({ viewport: { width: 390, height: 780 } })
    const errors = []
    page.on('pageerror', e => errors.push(e.message))
    page.setDefaultTimeout(5500)
    const source = readFileSync('src/phone/apps/' + name + '/index.html', 'utf8')
    await page.route('**/*', request => request.request().isNavigationRequest()
        ? request.fulfill({ contentType: 'text/html', body: source })
        : request.fulfill({ status: 204 }))
    await page.addInitScript(dom => {
        window.ordered = []
        window.phone = {
            on() {},
            close() {},
            async call(op, ...args) {
                if (op === dom + '.catalog') {
                    return [{ id: 'veh_1', name: 'Vice Explorer RV', maker: 'Brute', class_label: 'Camper', price: 65000, rv: true, atlas: 'motors', tile: '0', owned: false, top_str: '95 mph' }]
                }
                if (op === dom + '.detail') {
                    return { id: 'veh_1', name: 'Vice Explorer RV', maker: 'Brute', class_label: 'Camper', price: 65000, rv: true, atlas: 'motors', tile: '0', desc: 'Sleepable RV.', free_slots: [{ fac_id: 'f1', fac_name: 'Beach Lot', slot_idx: 1, slot_label: 'Bay 1' }] }
                }
                if (op === dom + '.buy') window.ordered.push(args)
                return { bank: 250000, px: 0, py: 0, lang: 'en', fleet: [], facilities: [{ id: 'f1', name: 'Beach Lot', area: 'Vice Beach', slots: 4, used: 0, x: 10, y: 20 }], showrooms: [] }
            }
        }
    }, domain)
    await page.goto('https://vicefix.invalid/app#home')
    await page.locator(catBtnId).click()
    await page.getByText('Vice Explorer RV', { exact: true }).first().click()
    await page.getByText('Order to Beach Lot · $65,000', { exact: true }).click()
    await page.locator('#sheet[open]').waitFor()
    await page.locator('#sh-yes').click()
    assert.deepEqual(await page.evaluate(() => window.ordered), [['veh_1', 'f1', 1]])
    assert.deepEqual(errors, [])
    await page.close()
    console.log('PASS', name, '1:1 Sunshine catalog & order')
}

try {
    await Promise.all([
        test('sunshine'),
        test('sunshine-patch'),
        test('leonida-marine'),
        test('sunshine-patch', false),
        testRealty(),
        testVehicleApp('leonida-motors', 'motors', 'rvs', '#to-rvs'),
        testVehicleApp('leonida-aviation', 'aviation', 'jets', '#to-jets'),
    ])
} finally {
    await browser.close()
}
