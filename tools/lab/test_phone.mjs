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

try {
    await Promise.all([test('sunshine'), test('sunshine-patch'), test('leonida-marine'), test('sunshine-patch', false)])
} finally {
    await browser.close()
}
