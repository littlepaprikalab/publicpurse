/// Plain-words notes for the federal jargon that shows up in notices.
///
/// Written here, not by Ember: each is a fixed, general definition of a term,
/// never a claim about a particular notice and never advice. The Notice screen
/// shows one under a passage Ember marked when the passage uses the term.
/// The list leans on what real notices say most often (Defense Logistics
/// Agency parts notices first, then services and construction).
class Gloss {
  Gloss(this.term, this.meaning, String pattern) : pattern = RegExp(pattern, caseSensitive: false);

  /// The term as shown, in bold: "Service Contract Act".
  final String term;

  /// What it means, written to follow "`term`, in plain words: ".
  final String meaning;
  final RegExp pattern;
}

final List<Gloss> kGlossary = [
  // Who can win, and how they're picked.
  Gloss('Approved source', 'the government buys this item only from companies it has already approved for it. '
      'Becoming one takes a separate review (a source approval request) that can take months.',
      r'approved (sources?|manufacturers?|suppliers?)|source approval'),
  Gloss('Sole source', 'the government plans to buy from one named company without a competition. '
      'The notice says whether others may still respond.',
      r'sole[- ]source|only one responsible source|single source'),
  Gloss('Source-controlled item', 'the item\'s drawing lists the only makers whose version is approved.', r'source[- ]control'),
  Gloss('Qualified products list', 'only products that have already passed government testing and made its list can be supplied.',
      r'qualified products? list|\bqpl\b'),
  Gloss('Set-aside', 'only businesses in the group named may compete.', r'set[- ]aside|total small business'),
  Gloss('Full and open', 'any company may compete, including large ones.', r'full and open|\bunrestricted\b'),
  Gloss('Sources sought', 'the government is asking who could do this work before it decides how to buy it. You reply; you don\'t bid.',
      r'sources sought|request for information|\brfi\b|market research'),
  Gloss('Size standard', 'the cutoff, in yearly revenue or number of employees, for counting as a small business on this job.',
      r'size standard'),
  Gloss('NAICS code', 'the industry code for this work. It also sets the size cutoff for counting as small.', r'\bnaics\b'),
  Gloss('Lowest price technically acceptable', 'the lowest-priced offer that meets every requirement wins.',
      r'lowest[- ]price(d)? technically acceptable|\blpta\b'),
  Gloss('Best value', 'price isn\'t the only thing judged; it\'s weighed against things like quality and past work.',
      r'best[- ]value|trade-?off'),
  Gloss('Past performance', 'work a company has done before, which the government uses to judge its offer.', r'past performance'),

  // What the work demands.
  Gloss('Security clearance', 'government approval to work with classified information. A company can\'t apply on its own: '
      'a government sponsor has to request it, and it often takes months.',
      r'security clearance|facility (security )?clearance|\b(top )?secret\b[^.]{0,12}clearance|\bts/sci\b'),
  Gloss('Background check', 'the government checks each worker\'s history before issuing a badge or pass to work on site.',
      r'base access|background (check|investigation)|\bpiv\b|common access card|\bcac\b'),
  Gloss('Site visit', 'a scheduled tour of the work site before offers are due. "Mandatory" means the notice requires you to attend.',
      r'site visit|site walk|walk-?through|pre-?(bid|proposal|quote) (conference|meeting)'),
  Gloss('Limits on subcontracting', 'the winning company must do a set share of the work itself (or with firms of the same '
      'small-business status) instead of passing it to others.',
      r'limitations? on subcontracting|perform at least \d+\s*(%|percent)|\d+\s*(%|percent) of the (cost|work|contract|amount)'),
  Gloss('Service Contract Act', 'service workers must be paid at least the wages and benefits the Labor Department sets '
      'for that kind of work in that area.',
      r'service contract (act|labor standards)'),
  Gloss('Davis-Bacon', 'construction workers must be paid at least the local wage rates the Labor Department sets.', r'davis[- ]bacon'),
  Gloss('Wage determination', 'the Labor Department\'s list of minimum wages and benefits for each kind of worker on the job.',
      r'wage determination|prevailing wage'),
  Gloss('Bond', 'a guarantee from a surety company, bought by the contractor, that it will keep its promises '
      '(sign, finish the work, pay its suppliers). The surety checks the company\'s finances first.',
      r'\b(bid|performance|payment|surety) bonds?\b|\bbonding\b'),
  Gloss('Quality control plan', 'a written plan for how the contractor checks that its own work meets the contract\'s standards.',
      r'quality control (plan|program)'),

  // Parts and goods.
  Gloss('Drawings not available', 'the government won\'t provide the drawings or specs for this item, so a company needs '
      'its own access to the design to make it.',
      r'(specifications|specs|drawings|plans|technical data)[^.]{0,40}\bnot\b[^.]{0,12}available|\bno (specifications|drawings|technical data)\b'),
  Gloss('Higher-level quality', 'the supplier must run a formal quality system that meets a standard such as ISO 9001 or AS9100.',
      r'higher[- ]level (contract )?(quality|inspection)|\biso[ -]?9001\b|\bas ?9100\b'),
  Gloss('Source inspection', 'a government inspector checks the goods at the supplier\'s plant before they ship.',
      r'source inspection|(inspection|acceptance) (and acceptance )?at (the )?(source|origin)'),
  Gloss('First article test', 'before full production, the supplier makes a first sample that the government tests and must approve.',
      r'first article'),
  Gloss('Critical item', 'a part whose failure could hurt people or cause serious damage, so making and checking it follows stricter rules.',
      r'critical safety item|flight[- ]critical|critical application item'),
  Gloss('Traceability', 'proof the item comes from the original maker: a paper trail, or a letter from the maker or its authorized distributor.',
      r'\boem\b|original equipment manufacturer|traceab|authorized (distributor|dealer|reseller)'),
  Gloss('Certificate of conformance', 'a signed statement from the supplier that what it delivers meets every requirement.',
      r'certificates? of (conformance|compliance)'),
  Gloss('New items only', 'only newly made items are accepted; no used, surplus or rebuilt ones.',
      r'newly manufactured|(refurbished|surplus|remanufactured|used)[^.]{0,40}\bnot\b[^.]{0,10}(acceptable|accepted|allowed|authorized)'),
  Gloss('Brand name or equal', 'offers may be the named brand or another product that meets the same specs.', r'brand[- ]name or equal'),
  Gloss('Item marking (MIL-STD-130)', 'each item must carry a permanent ID mark in the military\'s standard format.',
      r'mil-std-130|\buid\b|unique identification'),
  Gloss('JCP certification', 'a U.S.-Canada certification a company needs before it can get export-controlled drawings.',
      r'\bjcp\b|joint certification program|dd form 2345'),
  Gloss('Export-controlled', 'technical data that can\'t be shared with foreign persons without U.S. government approval.',
      r'\bitar\b|export[- ]control'),
  Gloss('CMMC', 'the Defense Department\'s cybersecurity rules for companies that handle its information. Each level has its own checks.',
      r'\bcmmc\b|cybersecurity maturity model'),
  Gloss('Buy American rules', 'rules on where the goods supplied may be made. The notice\'s clauses say which rule applies.',
      r'buy american|berry amendment|trade agreements act|\btaa\b'),

  // The contract itself.
  Gloss('Firm-fixed price', 'one agreed price. If the work costs the contractor more, it absorbs the difference.',
      r'firm[- ]fixed[- ]price|\bffp\b'),
  Gloss('Option years', 'a first (base) period, then extra periods (options) only if the government chooses to extend.',
      r'option (year|period)s?|base (year|period)'),
  Gloss('IDIQ contract', 'prices are set now; the work comes later as separate orders, with only a small minimum guaranteed.',
      r'\bidiq\b|indefinite[- ]delivery,? indefinite[- ]quantity'),
  // DLA's "Automated IDC (Indefinite Delivery Contract)": the family IDIQ belongs to, so no promise about a minimum.
  Gloss('Indefinite delivery contract', 'the government orders the item as it needs it over a set period, instead of all at once.',
      r'indefinite[- ]delivery (contract|type)|\bidc\b'),
  Gloss('Blanket purchase agreement', 'terms are agreed now for orders placed as needed. It isn\'t a promise of any work.',
      r'blanket purchase agreement|\bbpa\b'),

  // Signing up and getting paid.
  Gloss('SAM.gov registration', 'the government\'s free sign-up for companies that want federal work. '
      'It has to be active when a company submits an offer.',
      r'regist\w*[^.]{0,60}\b(sam|system for award management)\b|\b(sam|system for award management)\b[^.]{0,40}regist'),
  Gloss('UEI and CAGE code', 'the ID numbers a company gets when it registers on SAM.gov.', r'unique entity (id|identifier)|\buei\b|cage code'),
  Gloss('DIBBS', 'the Defense Logistics Agency\'s website for posting and answering its requests for quotes.', r'\bdibbs\b'),
  Gloss('Electronic submission', 'offers are sent online, through the website or email address the notice names.',
      r'electronic(ally)?[^.]{0,20}(submission|submitted|quotes?|offers?)|submitted electronically'),
  Gloss('No hard copies', 'the solicitation is online only; no paper copies are mailed.', r'hard cop(y|ies)'),
  Gloss('Wide Area WorkFlow', 'the Defense Department\'s online system for sending invoices and getting paid.',
      r'wide area work ?flow|\bwawf\b|\bpiee\b'),
];

/// The notes for one passage: up to [max] for terms in Ember's marked
/// [quotes]. Only when the marked words hold no term at all, one for the rest
/// of the [passage]. Terms in [seen] are skipped (and added), so a screen
/// explains each term once.
List<Gloss> glossesFor(Iterable<String> quotes, String passage, {Set<String>? seen, int max = 2}) {
  final done = seen ?? <String>{};
  final inQuotes = [for (final g in kGlossary) if (quotes.any(g.pattern.hasMatch)) g];
  final pool = inQuotes.isNotEmpty ? inQuotes : [for (final g in kGlossary) if (g.pattern.hasMatch(passage)) g];
  final out = <Gloss>[];
  for (final g in pool) {
    if (out.length >= (inQuotes.isNotEmpty ? max : 1)) break;
    if (done.add(g.term)) out.add(g);
  }
  return out;
}
