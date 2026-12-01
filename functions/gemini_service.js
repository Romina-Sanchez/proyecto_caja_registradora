const MAX_IMAGE_BYTES = 3 * 1024 * 1024;
const MAX_IMAGE_BASE64_LENGTH = Math.ceil(MAX_IMAGE_BYTES / 3) * 4;
const isText = (value, max) =>
  typeof value === 'string' && value.trim().length > 0 && value.length <= max;
const isOptionalText = (value, max) =>
  typeof value === 'string' && value.length <= max;
function validateRecognitionRequest(body) {
  if (!body || !['image/jpeg', 'image/png', 'image/webp'].includes(body.mimeType)) {
    return { error: 'La imagen debe ser JPEG, PNG o WebP.' };
  }
  if (typeof body.imageBase64 !== 'string' ||
      body.imageBase64.length > MAX_IMAGE_BASE64_LENGTH ||
      body.imageBase64.length % 4 !== 0 ||
      !/^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$/.test(body.imageBase64)) {
    return { error: 'La imagen codificada no es válida o excede 3 MiB.' };
  }
  const image = Buffer.from(body.imageBase64, 'base64');
  if (image.length === 0 || image.length > MAX_IMAGE_BYTES) {
    return { error: 'La imagen codificada no es válida o excede 3 MiB.' };
  }
  if (!Array.isArray(body.products) || body.products.length < 1 || body.products.length > 200) {
    return { error: 'products debe contener entre 1 y 200 productos.' };
  }
  const products = [];
  const ids = new Set();
  for (const product of body.products) {
    if (!product || !isText(product.id, 80) || !isText(product.name, 120) ||
        !isOptionalText(product.brand, 120) || !isOptionalText(product.presentation, 120) ||
        !isText(product.category, 80) || ids.has(product.id.trim())) {
      return { error: 'El catálogo enviado contiene un producto inválido.' };
    }
    ids.add(product.id.trim());
    products.push({
      id: product.id.trim(),
      name: product.name.trim(),
      brand: product.brand.trim(),
      presentation: product.presentation.trim(),
      category: product.category.trim(),
    });
  }
  if (!Number.isSafeInteger(body.objectsDetected) ||
      body.objectsDetected < 0 || body.objectsDetected > 100) {
    return { error: 'objectsDetected debe ser un entero entre 0 y 100.' };
  }
  return {
    value: {
      imageBase64: body.imageBase64,
      mimeType: body.mimeType,
      products,
      objectsDetected: body.objectsDetected,
    },
  };
}

function createGeminiRecognizer({ apiKey, model = 'gemini-3.5-flash-lite', fetchImpl = fetch } = {}) {
  if (!apiKey || !apiKey.trim()) return null;
  if (!/^[A-Za-z0-9._-]{1,100}$/.test(model)) {
    throw new Error('GEMINI_MODEL no tiene un formato válido.');
  }
  return async ({ imageBase64, mimeType, products, objectsDetected }) => {
    const prompt = [
      'Eres un asistente visual para una caja registradora. Analiza la fotografía y compara cada producto físico claramente visible con el catálogo incluido abajo.',
      'Usa texto y logotipo legibles, tipo de producto, sabor y presentación; no elijas una marca distinta por compartir color o categoría.',
      'ML Kit detectó ' + objectsDetected + ' objeto(s), pero ese dato solo orienta el análisis.',
      'Devuelve únicamente IDs que existan literalmente en el catálogo. No inventes identificadores ni precios.',
      'matched_product_ids contiene coincidencias seguras y puede repetir un ID solo si se ven varias unidades físicas del mismo producto.',
      'ambiguous_candidates contiene alternativas del catálogo para productos visibles que no puedas identificar con seguridad; no las incluyas en matched_product_ids.',
      'Si hay coincidencias seguras y ambiguas, usa MATCH y ambas listas. Usa AMBIGUOUS si solo hay alternativas o NOT_FOUND si no hay coincidencias ni alternativas.',
      'confidence debe ser un número entre 0 y 1 y detected_description una descripción breve de lo legible.',
      'Catálogo disponible:',
      JSON.stringify(products),
    ].join('\n');
    const schema = {
      type: 'OBJECT',
      properties: {
        status: { type: 'STRING', enum: ['MATCH', 'AMBIGUOUS', 'NOT_FOUND'] },
        matched_product_ids: { type: 'ARRAY', items: { type: 'STRING' } },
        ambiguous_candidates: { type: 'ARRAY', items: { type: 'STRING' } },
        confidence: { type: 'NUMBER' },
        detected_description: { type: 'STRING' },
      },
      required: [
        'status',
        'matched_product_ids',
        'ambiguous_candidates',
        'confidence',
        'detected_description',
      ],
    };
    const url = new URL(
      '/v1beta/models/' + model + ':generateContent',
      'https://generativelanguage.googleapis.com',
    );
    const response = await fetchImpl(url, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'x-goog-api-key': apiKey.trim(),
      },
      body: JSON.stringify({
        contents: [{
          parts: [
            { text: prompt },
            { inline_data: { mime_type: mimeType, data: imageBase64 } },
          ],
        }],
        generationConfig: {
          responseMimeType: 'application/json',
          responseSchema: schema,
          temperature: 0.1,
          maxOutputTokens: 2048,
        },
      }),
      signal: AbortSignal.timeout(40000),
    });
    if (!response.ok) throw new Error('Gemini provider request failed.');
    const decoded = await response.json();
    const parts = decoded?.candidates?.[0]?.content?.parts;
    const text = Array.isArray(parts)
      ? parts.find((part) => typeof part?.text === 'string')?.text
      : null;
    if (!text) throw new Error('Gemini provider returned an empty result.');
    const parsed = JSON.parse(text);
    const allowed = new Set(products.map((product) => product.id));
    const matched = Array.isArray(parsed.matched_product_ids)
      ? parsed.matched_product_ids.filter((id) => typeof id === 'string' && allowed.has(id))
      : [];
    const alternatives = Array.isArray(parsed.ambiguous_candidates)
      ? [...new Set(parsed.ambiguous_candidates.filter((id) => typeof id === 'string' && allowed.has(id)))]
      : [];
    return {
      status: matched.length ? 'MATCH' : alternatives.length ? 'AMBIGUOUS' : 'NOT_FOUND',
      matched_product_ids: matched,
      ambiguous_candidates: alternatives,
      confidence: Number.isFinite(parsed.confidence)
        ? Math.max(0, Math.min(1, parsed.confidence))
        : 0,
      detected_description: typeof parsed.detected_description === 'string'
        ? parsed.detected_description.slice(0, 400)
        : '',
    };
  };
}

module.exports = { validateRecognitionRequest, createGeminiRecognizer };
