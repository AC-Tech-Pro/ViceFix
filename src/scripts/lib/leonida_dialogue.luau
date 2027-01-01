--!strict
-- Leonida Rich Multi-Beat NPC Dialogue, Stories & Context Reactions (`scripts/lib/leonida_dialogue.luau`)
--
-- Gives every dealership broker, hotel receptionist, and animal handler across Leonida deep,
-- multi-beat rotating stories, local Vice City / Keys / Port Gellhorn lore, and dynamic
-- reactions to time of day, weather, owned properties/vehicles/pets, and active hotel stays.

local Dialogue = {}

export type StoryBeat = {
	line_id: string, -- "greet" | "buy" | "rent" | "adopt" | "test" | "gps" | "bye" | "reply"
	text: string,
	dur_ms: number?,
	speaker: string?, -- "npc" | "player"
	jason_text: string?,
	lucia_text: string?,
}

export type DialogueContext = {
	protagonist: string?, -- "jason" | "lucia"
	hour: number?,
	raining: boolean?,
	owned_cars: number?,
	owned_boats: number?,
	owned_air: number?,
	owned_pets: number?,
	active_pet_name: string?,
	hotel_nights: number?,
}

-- Rotation cursor per NPC so consecutive conversations NEVER repeat back-to-back!
local last_idx: { [string]: number } = {}

local STORIES: { [string]: { { StoryBeat } } } = {
	-- -----------------------------------------------------------------------
	-- HOTELS & MOTELS
	-- -----------------------------------------------------------------------
	y_hotel = {
		{
			{
				line_id = "greet",
				text = "Welcome back to the Y Hotel. Floor seven just came out of a private renovation — ocean breeze hits the balcony around five every afternoon.",
				jason_text = "Good seeing you back at the Y Hotel, sir. Floor seven just came out of renovation — ocean breeze hits that balcony around five every afternoon.",
				lucia_text = "Welcome back to the Y Hotel, ma'am. Floor seven just came out of renovation — the sunset view off Suite 701's balcony is unbeatable.",
			},
			{
				line_id = "reply", speaker = "player",
				text = "Sounds like our kind of spot. Appreciate the quiet treatment.",
				jason_text = "Sounds quiet enough. Appreciate you keeping the place low-key.",
				lucia_text = "Ocean view and zero nosy neighbors — that's exactly what I'm looking for.",
			},
			{ line_id = "bye", text = "Take either lobby elevator straight up to the seventh floor whenever you hold a keycard — minibar's stocked fresh daily." },
		},
		{
			{ line_id = "greet", text = "Quiet night down on Ocean Drive compared to last weekend. A yacht broker threw his keys off the rooftop pool deck after losing a high-stakes hand." },
			{ line_id = "test", text = "Security fished them out of a palm planter at three in the morning. That's Ocean Beach for you — everyone wants the skyline until the tab arrives." },
			{ line_id = "bye", text = "Let me know if you need Suite 701 unlocked or extended. Fresh espresso and cold champagne are waiting upstairs." },
		},
		{
			{ line_id = "greet", text = "The elevators here are original Art Deco brass under the modern panels — you can still feel the old Vice City glamour in the corridors." },
			{ line_id = "test", text = "Before the resort buyout, boxers and smugglers used to trade suitcases in the seventh-floor stairwell. Nowadays it's mostly tech founders and diplomats." },
		},
		{
			{ line_id = "greet", text = "If you're staying with us, don't bother fighting beach traffic for dinner. The in-suite minibar carries local Cuban espresso and grilled steaks straight from our kitchen." },
			{ line_id = "bye", text = "Your keycard stays active on the door lock for every day on your reservation — walk right in anytime." },
		},
	},
	sweetbay_inn = {
		{
			{
				line_id = "greet",
				text = "Capri moves at half the speed of Vice City, and honestly that's why folks drive all the way across the state to sleep here.",
				jason_text = "Good seeing you in Capri, man. Town moves at half the speed of Vice City — best place on the coast to lay low.",
				lucia_text = "Welcome to Sweetbay, ma'am. Capri moves at half the speed of Vice City, and you can actually hear the waves at night.",
			},
			{
				line_id = "reply", speaker = "player",
				text = "Quiet beach air beats highway sirens any night.",
				jason_text = "Yeah, quiet water beats sirens on Ocean Drive every time.",
				lucia_text = "Honestly? A breeze off the bay and nobody asking questions sounds perfect.",
			},
			{ line_id = "test", text = "You can hear the shrimp boats throttle down in the bay right before sunrise. Units 102 and 103 both open right onto the breezy walkway." },
		},
		{
			{ line_id = "greet", text = "My uncle built the east wing back in ninety-four with storm shutters thick enough to shrug off a Category Four hurricane." },
			{ line_id = "test", text = "Most guests just use us as a staging stop before heading up to Port Gellhorn or down toward the Keys. Door lock clears automatically once you check in." },
		},
		{
			{ line_id = "greet", text = "Pet Pep Vet right down the road sends half our weekend guests over — folks adopt a Shepherd in Capri and realize they're too tired to drive back to Vice City." },
			{ line_id = "bye", text = "Room fridge is stocked with cold beer and deli sandwiches if you get hungry late." },
		},
	},
	sunlite_motel = {
		{
			{
				line_id = "greet",
				text = "Sunlite's been standing on South Ocean Beach since the neon sign actually hummed loud enough to keep the pelicans awake.",
				jason_text = "Sunlite's been standing on South Ocean Beach forever, brother — neon humming, doors solid, zero corporate bullshit.",
				lucia_text = "Welcome to the Sunlite, girl. We've held this South Ocean Beach corner since the eighties — no ID scans, no nosy bellhops.",
			},
			{
				line_id = "reply", speaker = "player",
				text = "That's exactly how I like my motels.",
				jason_text = "Cash upfront, solid deadbolt — works for me.",
				lucia_text = "Retro neon and privacy right off the beach? Sold.",
			},
			{ line_id = "bye", text = "We don't ask for ID copies or credit holds here. Pay for your nights, walk right into Room 204 or 205, lock the deadbolt." },
		},
		{
			{ line_id = "greet", text = "Last Tuesday a guy rolled into the lot on a jet ski trailer with zero bumper left on his pickup and paid cash for a whole week." },
			{ line_id = "test", text = "Didn't come out for two days except to raid the vending machine. That's the kind of peace and quiet you can't buy at a luxury resort." },
		},
		{
			{ line_id = "greet", text = "AC blows ice cold and the mattresses were swapped out last month — don't let the retro stucco fool you." },
			{ line_id = "bye", text = "Grab a room whenever you need to lay low near the beach." },
		},
	},
	velvet_palm_motel = {
		{
			{
				line_id = "greet",
				text = "Velvet Palm sits right between the Tequesta high-rises and the old Crosstown warehouses — five minutes from anywhere, yet nobody ever thinks to look here.",
				jason_text = "Velvet Palm sits right between Tequesta and Crosstown, man — five minutes from any highway ramp, and nobody ever checks the courtyard.",
				lucia_text = "Welcome to Velvet Palm. We're tucked right between Tequesta's towers and Crosstown — five minutes from everything, off everybody's radar.",
			},
			{
				line_id = "reply", speaker = "player",
				text = "Off the radar is worth double the room rate.",
				jason_text = "Close to the highway and off the radar. Can't ask for much else.",
				lucia_text = "Easy in, easy out, right near the center of town — I like it.",
			},
			{ line_id = "test", text = "Couriers, private eyes, mechanics off the night shift — everyone passes through Rooms 104 and 105 sooner or later." },
		},
		{
			{ line_id = "greet", text = "Used to have a jazz lounge next door back in the eighties. Folks say you can still find old poker chips wedged behind the nightstands." },
			{ line_id = "bye", text = "Room door stays unlocked for your full paid stay. Minibar's right beside the bed." },
		},
		{
			{ line_id = "greet", text = "If you're picking up a car over at Pegassi Plaza or Sunrise Autos, park right outside the courtyard — we keep an eye on the lot all night." },
		},
	},
	manatee_motel = {
		{
			{
				line_id = "greet",
				text = "Right off the Keys highway — last honest bed before the bridges stretch out over the salt flats.",
				jason_text = "Pull right in, friend — last honest motel before the Keys bridges stretch over the salt flats.",
				lucia_text = "Welcome to Manatee Roadside, ma'am. Last clean bed and hot shower before the Keys highway opens up.",
			},
			{
				line_id = "reply", speaker = "player",
				text = "Beats sleeping on the shoulder out by the bridges.",
				jason_text = "Good spot to crash before hitting the bridges south.",
				lucia_text = "After that drive down from Vice City, a real mattress sounds amazing.",
			},
			{ line_id = "test", text = "Bush pilots flying out of Southpoint Strip crash here whenever coastal fog pins them to the tarmac. Half of them still smell like avgas and swamp mud." },
		},
		{
			{ line_id = "greet", text = "Watch the drainage canal behind the parking strip after dusk — a twelve-foot gator likes to sun himself near the dumpster when the kitchen throws out scraps." },
			{ line_id = "bye", text = "Keys are ready whenever you want a room for a day or a week." },
		},
		{
			{ line_id = "greet", text = "Cheap nightly rate, cold beer in the room cooler, and zero questions asked if you pull in at three in the morning." },
		},
	},
	gellhorn_motel = {
		{
			{
				line_id = "greet",
				text = "Starlet Motel's been hosting Port Gellhorn racers, long-haul truckers, and folks passing through Kelly County for thirty years.",
				jason_text = "Welcome to the Starlet, brother. Thirty years hosting Port Gellhorn racers and guys who don't want their plates logged downtown.",
				lucia_text = "Welcome to Starlet Motel. We've got four clean units freshly opened up — zero lobby crowds, walk straight up to your door.",
			},
			{ line_id = "test", text = "When Gellhorn Raceway runs midnight bike brackets, you can hear those literbikes screaming all the way up the hillside." },
			{ line_id = "bye", text = "Walk straight up to Unit 11, 12, 14, or 15 once you're checked in — no elevator queues out here." },
		},
		{
			{ line_id = "greet", text = "Port Gellhorn used to be all shipping docks and pawn shops, now everybody's chasing fast money from the coast. Still feels like the real Leonida up here." },
			{
				line_id = "reply", speaker = "player",
				text = "Feels good to get out of Vice City traffic for a night.",
				jason_text = "Yeah, beats sitting bumper to bumper on the causeway.",
				lucia_text = "Honestly? A quiet room up in Gellhorn sounds pretty good right now.",
			},
			{ line_id = "test", text = "Room's got a proper bed, wardrobe closet, and stocked mini-fridge so you can recover before heading back down the interstate." },
		},
	},
	big_day_motel = {
		{
			{
				line_id = "greet",
				text = "Welcome to Big Day Motel out here in Ambrosia — halfway between the cane fields and the highway ramps, so nobody bothers you.",
				jason_text = "Big Day Motel, Ambrosia's quietest stretch of asphalt — park right outside your door and nobody asks twice.",
				lucia_text = "Welcome to Big Day Motel. Halfway between the cane fields and the interstate — quiet courtyard, clean sheets, zero drama.",
			},
			{
				line_id = "reply", speaker = "player",
				text = "Low profile is the whole point.",
				jason_text = "Good to know. Just need a clean bed and a place to park.",
				lucia_text = "Quiet courtyard, ground floor — works for me.",
			},
			{ line_id = "bye", text = "Unit Two stays unlocked on your keycard for every day on your stay. Cold drinks waiting in the mini-fridge." },
		},
		{
			{ line_id = "greet", text = "Mill workers from Ambrosia used to fill half these rooms every Friday night. Nowadays it's mostly long-haul drivers and folks heading up toward Mount Kalaga." },
			{ line_id = "bye", text = "Let me know whenever you want to book a night or extend your stay." },
		},
	},
	tallaloko_resort = {
		{
			{
				line_id = "greet",
				text = "Welcome to Tallaloko Lakeside Resort. Up here under Mount Kalaga's pines, the air drops ten degrees the moment the sun clears the ridge.",
				jason_text = "Welcome to Tallaloko, sir. Up here under Mount Kalaga's pines you're miles away from Vice City noise.",
				lucia_text = "Welcome to Tallaloko, ma'am. Between the lake breeze and the mountain bistro, most guests never want to drive back down south.",
			},
			{
				line_id = "reply", speaker = "player",
				text = "Worth the drive up from the coast.",
				jason_text = "Worth the drive up here. Good view over the water.",
				lucia_text = "I could definitely get used to waking up by this lake.",
			},
			{ line_id = "bye", text = "Lifetime VIP membership unlocks private lodge rest, complimentary bistro meals, and full vehicle valet anytime you pass through." },
		},
		{
			{ line_id = "greet", text = "Half our members fly a Dodo seaplane straight onto Lake Tallaloko and dock below the pines for lunch. No valet queue beats a private cove." },
			{ line_id = "bye", text = "Speak with me anytime at the concierge desk for suites, refreshments, or valet service." },
		},
	},

	-- -----------------------------------------------------------------------
	-- VEHICLE DEALERSHIPS & REAL ESTATE BROKERAGES
	-- -----------------------------------------------------------------------
	sunrise_luxury_autos = {
		{
			{
				line_id = "greet",
				text = "Pegassi Plaza isn't a car lot — it's a gallery. Every Emerus, Thrax, and collector classic we move has provenance papers thicker than a phone book.",
				jason_text = "Welcome to Pegassi Plaza, man. You look like someone who actually respects horsepower — every Emerus and classic here is hand-picked.",
				lucia_text = "Welcome to Pegassi Plaza. You've got an eye for style — every Emerus, Thrax, and vintage wedge on this plaza is collector grade.",
			},
			{
				line_id = "reply", speaker = "player",
				text = "Let's see what you've got on the floor.",
				jason_text = "I care more about how it pulls off the line than the paperwork, but let's take a look.",
				lucia_text = "If I'm dropping real money on a car in Vice City, it better turn heads on Ocean Drive.",
			},
			{ line_id = "bye", text = "Browse the floor whenever you're ready — each chassis rolls right onto the brick in front of you so you can inspect the lines up close." },
		},
		{
			{ line_id = "greet", text = "People ask why we keep the vintage '95 Cheetah and '96 Infernus beside modern carbon hypercars. Simple: real Vice City money respects history." },
			{ line_id = "test", text = "Anyone can lease a modern twin-turbo. Showing up to Ocean Beach in an analog V12 wedge tells the valet you actually know cars." },
		},
		{
			{ line_id = "greet", text = "Make sure your bays are open before signing — we deliver straight to your garage or hand you the fob right here on the plaza." },
			{ line_id = "test", text = "And if you ever want to feel the torque before committing, take any floor model out on a supervised boulevard run." },
		},
	},
	salton_street_autos = {
		{
			{ line_id = "greet", text = "Over at Pegassi Plaza they charge you fifty grand just for the espresso while you wait. Here in Salton, you pay for steel, displacement, and tires that bite — plus full road-ready RVs." },
			{
				line_id = "reply", speaker = "player",
				text = "That's more my speed.",
				jason_text = "Now you're talking. Practical torque beats velvet ropes every day.",
				lucia_text = "Good — I'm here for something that runs hard, not fancy showroom coffee.",
			},
			{ line_id = "test", text = "That '19 Buffalo will walk half the European coupes on a highway roll, and our Voyager and Trotter campers let you sleep anywhere across Leonida." },
		},
		{
			{ line_id = "greet", text = "My brother used to wrench for underground street crews out by Crosstown before we opened this forecourt. Every coupe and muscle car here gets compression-checked by hand." },
			{ line_id = "bye", text = "Scroll through the lineup whenever you want — we pull each car right onto the sunlit apron so you see exactly what you're buying." },
		},
		{
			{ line_id = "greet", text = "The Obey 8F Drafter is our sleeper favorite when Leonida rain dumps three inches in ten minutes. All-wheel grip keeps you out of the palm trees." },
		},
	},
	gellhorn_motorsports = {
		{
			{
				line_id = "greet",
				text = "Gellhorn pit lane's the only place in Leonida where you can smell race fuel and watch somebody dyno-tune an SFB 1000 before breakfast.",
				jason_text = "You look like you actually know how to counter-steer, man — welcome to Gellhorn pit lane, where every bike gets dyno-tuned before breakfast.",
				lucia_text = "Welcome to Gellhorn pit lane. Half the guys in Vice City buy literbikes for Instagram — you look like you'd actually pin the throttle.",
			},
			{
				line_id = "reply", speaker = "player",
				text = "Let's see what you've got on the paddock.",
				jason_text = "Give me tight brakes and clean throttle response and we're good.",
				lucia_text = "Fast, loud, and easy to weave through traffic — show me what's tuned.",
			},
			{ line_id = "test", text = "If you're cutting through Mount Kalaga trails, take the Maibatsu Sanchez. If you want to erase the interstate in twenty minutes, the Carbon RS is waiting." },
		},
		{
			{ line_id = "greet", text = "I raced supersport brackets here for six seasons before taking over the paddock dealership. Trust me: lean angle matters more than chrome." },
			{ line_id = "bye", text = "Flip through our bikes right here on the pit apron — once you buy, you ride straight off the line." },
		},
		{
			{ line_id = "greet", text = "Even the Western Nightblade gets a full suspension re-valve before we hand over the keys. No sloppy choppers leave my pit bay." },
		},
	},
	vice_dock_yachts = {
		{
			{
				line_id = "greet",
				text = "Half of Vice City only sees the skyline from traffic. Step onto a fifty-foot flybridge out past the harbor buoys and the whole city belongs to you.",
				jason_text = "Captain, welcome to Vice Dock. Step onto a fifty-foot flybridge past the buoys and you'll never miss gridlock on Ocean Drive.",
				lucia_text = "Welcome to Vice Dock Yachts. Seeing the Vice City skyline from your own teak deck beats every rooftop bar in town.",
			},
			{
				line_id = "reply", speaker = "player",
				text = "Open water never gets old.",
				jason_text = "Twin diesel engines and open ocean — hard to beat.",
				lucia_text = "Now that's the kind of view I've been working for. Show me the slips.",
			},
			{ line_id = "test", text = "We moor the Calder Yakuruna out at Manatee Pier because regular harbor slips can't swing a ninety-two-foot beam without clipping pilings." },
		},
		{
			{ line_id = "greet", text = "Thirty years running charters from Vice Harbor to the Keys taught me one rule: buy hull weight for the Atlantic, buy twin outboards for the bay." },
			{ line_id = "bye", text = "Browse our yachts right off the seawall — each vessel streams live into the harbor basin so you can judge her silhouette on the water." },
		},
		{
			{ line_id = "greet", text = "The Speeder 700 GT hits seventy-two knots on flat morning water. Coast Guard doesn't even bother spinning up unless you wake a no-wake zone." },
		},
	},
	key_lento_boatworks = {
		{
			{
				line_id = "greet",
				text = "Down here in the Keys, a boat isn't a luxury — it's your pickup truck. Half these islands don't even have a paved shoulder.",
				jason_text = "Down here in the Keys, buddy, a tough hull is your pickup truck — half these mangrove channels don't even have a road.",
				lucia_text = "Welcome to Key Lento Boatworks. Down here in the Keys, a reliable boat is freedom — gets you places patrol cruisers can't follow.",
			},
			{
				line_id = "reply", speaker = "player",
				text = "Good to have something built for rough water.",
				jason_text = "Yeah, I want something that handles shallow flats and offshore chop.",
				lucia_text = "Fast in the channels and steady on open swell — let's see your lineup.",
			},
			{ line_id = "test", text = "Got Airgators that'll skim two inches of sawgrass marsh in the Grassrivers, and L35P center consoles that shrug off six-foot offshore swells." },
		},
		{
			{ line_id = "greet", text = "Word of advice: keep an eye on your marine fuel gauge when running wide open down the Keys chain. Dockside marina boatworks right here also handles repairs, hull paint, and scuba rigs." },
			{ line_id = "bye", text = "Take a look at the lineup in the cove — every hull floats right in front of the pier while you browse." },
		},
		{
			{ line_id = "greet", text = "A guy came through last summer trying to tow a marlin bigger than his kayak back to shore. Came back the next morning and bought a Rugger Hemming." },
		},
	},
	autograph_exec_air = {
		{
			{
				line_id = "greet",
				text = "Welcome to the private apron at VCIA. Commercial terminals take two hours to clear security; our clients taxi from hangar door to Atlantic airspace in four minutes.",
				jason_text = "Welcome to the VCIA private apron, sir. Four minutes from hangar door to Atlantic airspace — zero terminal queues.",
				lucia_text = "Welcome to Autograph Executive Air. Commercial terminals are for tourists; our clients climb over the Vice City coastline on their own schedule.",
			},
			{
				line_id = "reply", speaker = "player",
				text = "Time to see Leonida from ten thousand feet.",
				jason_text = "Nothing beats clearing the clouds without waiting on traffic.",
				lucia_text = "Private hangar, clean runway, zero lines — show me the fleet.",
			},
			{ line_id = "test", text = "The Lapwing Nimbus is our crown jewel — whisper-quiet cabin, intercontinental range, and climbs past weather cells before the tower finishes clearing you." },
		},
		{
			{ line_id = "greet", text = "For Star Island and rooftop hops, nothing touches the Buckingham Volatus. Carbon blades, zero vibration, and fastest point-to-point cruise in Leonida." },
			{ line_id = "bye", text = "Every jet and rotorcraft rolls onto the VCIA display apron as you browse our ledger." },
		},
		{
			{ line_id = "greet", text = "If you haven't secured our VCIA Executive Hangar yet, talk to Victoria at Premier Realty — large jets need proper wingspan clearance." },
		},
	},
	southpoint_bush_air = {
		{
			{
				line_id = "greet",
				text = "Out here at Southpoint we don't care about marble lounges. We care about short takeoff rolls, sturdy landing struts, and pontoons that don't leak.",
				jason_text = "Welcome to Southpoint Strip, man. No marble lounges here — just honest bush planes, short takeoff rolls, and pontoons that don't leak.",
				lucia_text = "Welcome to Southpoint Bush Air. If you want to drop onto Lake Tallaloko or a Keys sandbar without filing flight plans, you're at the right strip.",
			},
			{
				line_id = "reply", speaker = "player",
				text = "Rugged and reliable beats shiny paint.",
				jason_text = "Short strip, water floats — that's real utility.",
				lucia_text = "Anywhere a pontoon can touch down sounds good to me.",
			},
			{ line_id = "test", text = "The Mammoth Dodo is still the smartest aircraft in Leonida — land on dirt, asphalt, Lake Bonner, or right next to your Keys stilt house." },
		},
		{
			{ line_id = "greet", text = "Flew mail and bush charters across the Grassrivers for twenty years. If your engine quits over sawgrass, a radial Duster glides like a kite." },
			{ line_id = "bye", text = "Check out the tarmac lineup — we wheel every prop plane and Sea Sparrow right out front while you browse." },
		},
		{
			{ line_id = "greet", text = "That Lipwing Mallard stunt plane will pull seven Gs if your stomach can take it. Just watch the bridge cables if you buzz the Keys." },
		},
	},
	vice_premier_realty = {
		{
			{
				line_id = "greet",
				text = "Star Island, Leaf Links, Vespucci — real estate in Vice City isn't just square footage, it's leverage. Every estate we represent comes with private multi-bay garages, bed quarters, and stocked kitchens.",
				jason_text = "Star Island, Leaf Links, Vespucci — if you're upgrading from small garages, every estate we represent gives you multi-bay parking, boat slips, and real privacy.",
				lucia_text = "Star Island, Leaf Links, Vespucci — real estate in Vice City is power. Every estate on my books comes with multi-car bays, waterfront docks, and real security.",
			},
			{
				line_id = "reply", speaker = "player",
				text = "Show me what's on the market.",
				jason_text = "Multi-car space and a quiet driveway? Yeah, let's see the listings.",
				lucia_text = "We didn't come this far to stay in a motel forever. Show me the best ones.",
			},
			{ line_id = "test", text = "We run live aerial property tours right from my tablet feed — scroll through any listing and you'll inspect the actual estate in real time before setting GPS." },
		},
		{
			{ line_id = "greet", text = "Between you and me, the Vespucci and Star Island mansions have enough landscaped grounds to house exotic sanctuaries without a single HOA complaint." },
			{ line_id = "bye", text = "We also broker Manatee Superyacht Pier and the VCIA Executive Hangar directly right here at the desk." },
		},
		{
			{ line_id = "greet", text = "Peacock Bay Houseboat is one of the rarest titles on the bay — wake up to gentle harbor swell with zero landlocked neighbors." },
		},
	},
	south_leonida_realty = {
		{
			{
				line_id = "greet",
				text = "Not everybody needs a million-dollar marble palace on Star Island. Sometimes a solid cottage in Hamlet or a timber cabin up by Lake Tallaloko is worth ten times more.",
				jason_text = "Hey — not everybody wants marble pillars and Star Island paparazzi. A solid cabin or multi-bay lock-up out in the county beats flashy walls any day.",
				lucia_text = "Welcome to South Leonida Realty. Whether you want a quiet Keys bungalow, a Hamlet home, or extra lock-up garages across every district, I've got clean deeds.",
			},
			{
				line_id = "reply", speaker = "player",
				text = "Practical roofs and garage space — let's see what you've got.",
				jason_text = "Give me honest walls, a yard, and space to stash cars.",
				lucia_text = "Smart investments all over the map — pull up the listings.",
			},
			{ line_id = "test", text = "Every single home on my books includes working bays for your ride, a proper bed, wardrobe closet, and kitchen access — plus over thirty standalone garages across Leonida." },
		},
		{
			{ line_id = "greet", text = "Scroll through our listings and I'll pull up a live exterior tour of every house, cabin, and lock-up garage across the county." },
			{ line_id = "bye", text = "Plus, almost all our county lots have wide yards if you ever decide to build a stable or exotic enclosure." },
		},
		{
			{ line_id = "greet", text = "Waning Sands Trailer out in Kelly County is still my favorite stealth safehouse — dead quiet gravel road, zero traffic, plenty of driveway space." },
		},
	},

	-- -----------------------------------------------------------------------
	-- PET SHOPS & EXOTIC SANCTUARY
	-- -----------------------------------------------------------------------
	vice_pet_boutique = {
		{
			{
				line_id = "greet",
				text = "Every dog and cat in our care gets full health screening, obedience work, and socialization before adoption. A good K9 reads a room faster than any bodyguard.",
				jason_text = "Welcome to Vice Pet Boutique, man. Our coastal K9s and shepherds read a room faster than any bodyguard — zero hesitation once they bond with you.",
				lucia_text = "Welcome to Vice Pet Boutique! Every companion here is health-screened and trained — whether you want a sharp Belgian Malinois or a sweetheart for the penthouse.",
			},
			{
				line_id = "reply", speaker = "player",
				text = "Good company never hurts.",
				jason_text = "Always good having a loyal dog watching your six.",
				lucia_text = "A smart dog that stays by your side? Hard to beat that.",
			},
			{ line_id = "test", text = "Browse our roster and we'll bring each companion right onto the showcase mat in front of you so you can see their build and temperament up close." },
		},
		{
			{ line_id = "greet", text = "Our Belgian Malinois and German Shepherds are former coastal security pups — fiercely loyal once bonded, and they'll jump into action the second anyone threatens you." },
			{ line_id = "bye", text = "Keep kibble on hand and give them plenty of affection — a well-fed, bonded companion never leaves your flank." },
		},
		{
			{ line_id = "greet", text = "Living in an apartment or beachfront condo? French Bulldogs, Shorthair cats, and Scarlet Macaws adapt effortlessly to indoor suites." },
		},
	},
	pet_pep_vet = {
		{
			{
				line_id = "greet",
				text = "Welcome to Pet Pep Veterinary here in Capri! We started as a small coastal clinic and ended up matching half the county with their best friends.",
				jason_text = "Hey there, welcome to Pet Pep in Capri! Looking for a trail dog or a yard guardian? Every pup here is healthy, vaccinated, and ready to ride.",
				lucia_text = "Welcome to Pet Pep Veterinary, ma'am! Half of Capri got their best friend right off this patio — wait till you meet our Labradors and otters.",
			},
			{
				line_id = "reply", speaker = "player",
				text = "Let's meet who's waiting for a home.",
				jason_text = "Alright, let's see who's ready to ride shotgun.",
				lucia_text = "Show me who's up for adoption — I'm already weak for half of them.",
			},
			{ line_id = "test", text = "Labradors love riding shotgun out to the beaches, while Dobermans and Rottweilers will watch your porch all night without blinking." },
		},
		{
			{ line_id = "greet", text = "Don't forget our River Otters and hand-raised Raccoons — clever little troublemakers, completely house-broken, and they adore gourmet kibble." },
			{ line_id = "bye", text = "Take a look at our animals right out front — each one steps right up as you browse." },
		},
	},
	key_lento_exotics = {
		{
			{
				line_id = "greet",
				text = "Slow movements around the fencing, friend. Every panther, tiger, bear, and gator here was rescued from private collectors who bit off more than they could chew.",
				jason_text = "Easy around the pens, brother. Every big cat, bear, and gator here is pure muscle — earn their trust with real meat and a proper yard enclosure.",
				lucia_text = "Step slow near the fence, ma'am — these rescues respect calm nerve over loud talk, and you've got plenty of nerve.",
			},
			{
				line_id = "reply", speaker = "player",
				text = "Respect goes both ways.",
				jason_text = "Good thing I've got the yard space and the nerve for it.",
				lucia_text = "A panther pacing the lawn beats an alarm system any day.",
			},
			{ line_id = "test", text = "Build a reinforced enclosure on an owned yard home first — Predator Compound for big cats and bears, Gator Lagoon for marsh reptiles, Timber Stable for horses and boars." },
		},
		{
			{ line_id = "greet", text = "That Shadow Black Panther? Raised her from six weeks old after a Keys storm washed out her pen. Quiet as smoke, faster than a dirt bike over fifty yards." },
			{ line_id = "bye", text = "Browse the roster and I'll bring each animal onto the viewing apron right in front of us so you can look them in the eye." },
		},
		{
			{ line_id = "greet", text = "Keep prime raw cuts stocked if you're walking a Bengal Tiger or American Alligator through town. Hungry apex predators get irritable real fast." },
		},
	},

	-- -----------------------------------------------------------------------
	-- MAIN SAFEHOUSE HOUSEHOLD (PARTNER & TOMÁS)
	-- -----------------------------------------------------------------------
	safehouse_partner = {
		{
			{
				line_id = "greet",
				text = "Place feels good once we get our bags unpacked. Kitchen's stocked, bed's ready, and nobody's knocking.",
				jason_text = "Feels good having a real base again, Jason. Bags are unpacked, coffee's fresh, and the neighborhood's quiet.",
				lucia_text = "Not a bad roof over our heads, Lucia. Unpacked our gear and checked the locks — feels solid here.",
			},
			{
				line_id = "reply", speaker = "player",
				text = "Good to be home for a bit.",
				jason_text = "Yeah, we needed a spot like this. Feels right.",
				lucia_text = "Finally feels like ours. Let's enjoy the quiet while it lasts.",
			},
		},
		{
			{
				line_id = "greet",
				text = "Grabbed a fresh pot of Cuban coffee and sorted the garage keys on the counter. Ready whenever you want to head out.",
				jason_text = "Made a fresh pot of cafecito and left your keys by the door. Stay sharp out there if you're rolling solo.",
				lucia_text = "Left the garage keys by the door and checked the perimeter. Holler if you want backup before heading out.",
			},
		},
	},
	safehouse_tomas = {
		{
			{
				line_id = "greet",
				text = "Whoa — this new place is way bigger than the old one! Do I get the room by the window?",
				jason_text = "Whoa, Jason — this place is way nicer than the old spot! Did you see the yard outside?",
				lucia_text = "Whoa, Lucia — this place is awesome! Way more room than before, and the couch is actually comfortable!",
			},
			{
				line_id = "reply", speaker = "player",
				text = "Make yourself at home, kid.",
				jason_text = "Take whichever spot you like, Tomás. Just keep your stuff off the kitchen counter.",
				lucia_text = "Glad you like it, Tomás. Make yourself comfortable — you're safe here.",
			},
		},
		{
			{
				line_id = "greet",
				text = "I stayed inside like you asked and watched the street from the window — totally quiet out there.",
				jason_text = "Kept an eye on the street like you showed me, Jason. Totally quiet out there today.",
				lucia_text = "Everything's cool here, Lucia — I didn't touch your stuff on the table, promise!",
			},
		},
	},
}

-- Dynamic context-sensitive bonus story beat (time/weather/owned assets!)
local function build_contextual_story(venue_id: string, ctx: DialogueContext?): { StoryBeat }?
	if ctx == nil then return nil end
	local h = ctx.hour or 12
	if ctx.raining == true then
		return {
			{ line_id = "greet", text = "Classic Leonida squall rolling in off the coast — dumps buckets for twenty minutes and leaves the asphalt steaming." },
			{ line_id = "test", text = "Good excuse to take your time browsing inside and stay dry until the clouds break." },
		}
	end
	if type(ctx.hotel_nights) == "number" and ctx.hotel_nights > 0 then
		return {
			{ line_id = "greet", text = string.format("Looks like your keycard is still active for %d more day%s — your room door stays unlocked around the clock.", ctx.hotel_nights, if ctx.hotel_nights == 1 then "" else "s") },
			{ line_id = "bye", text = "Need fresh minibar food or a night's rest? Walk straight into your room anytime." },
		}
	end
	if type(ctx.active_pet_name) == "string" and ctx.active_pet_name ~= "" then
		return {
			{ line_id = "greet", text = "That " .. ctx.active_pet_name .. " walking with you looks sharp and well-cared-for — you don't see bond like that every day." },
			{ line_id = "bye", text = "Keep treats handy and they'll watch your back anywhere in Leonida." },
		}
	end
	if h >= 22 or h < 5 then
		return {
			{ line_id = "greet", text = "Late-night shift is when the serious deals happen in Leonida. Half the city's asleep and the roads are wide open." },
			{
				line_id = "reply", speaker = "player",
				text = "Quiet hours are the best time to get things done.",
				jason_text = "Less traffic, fewer questions. Works for me.",
				lucia_text = "Vice City always feels better after midnight anyway.",
			},
			{ line_id = "test", text = "Take your time — I'm on desk duty till sunrise." },
		}
	end
	if (ctx.owned_air or 0) > 0 and (venue_id == "autograph_exec_air" or venue_id == "southpoint_bush_air") then
		return {
			{ line_id = "greet", text = "Good seeing a repeat aviator back on the apron — your hangar bird is looking clean and flight-ready." },
			{ line_id = "bye", text = "Ready to expand the fleet or add a helicopter to your strip?" },
		}
	end
	if (ctx.owned_boats or 0) > 0 and (venue_id == "vice_dock_yachts" or venue_id == "key_lento_boatworks") then
		return {
			{ line_id = "greet", text = "Good to see an experienced skipper back on the pier — once you own one hull in Leonida, the water keeps pulling you back for a bigger one." },
		}
	end
	return nil
end

function Dialogue.next_story(venue_id: string, ctx: DialogueContext?): { StoryBeat }
	local pool = STORIES[venue_id]
	if pool == nil or #pool == 0 then
		return {
			{ line_id = "greet", text = "Good to see you. Leonida's busier than ever this week — let me know whenever you're ready to browse." },
		}
	end

	local prev = last_idx[venue_id] or 0
	-- Every 3rd conversation weave in a dynamic weather/time/ownership reaction if available!
	if prev > 0 and (prev % 3 == 0) then
		local dyn = build_contextual_story(venue_id, ctx)
		if dyn ~= nil then
			last_idx[venue_id] = prev + 1
			return dyn
		end
	end

	local idx = (prev % #pool) + 1
	last_idx[venue_id] = idx
	return pool[idx]
end

return Dialogue
