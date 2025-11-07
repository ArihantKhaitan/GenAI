# create_genai_project.ps1
# Run this from the folder where you want the project created.
# Example: PS C:\Users\ariha\Desktop\Projects\Genai> .\create_genai_project.ps1

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Get-Location
Write-Host "Creating GenAI project at $root" -ForegroundColor Cyan

# Directories
$dirs = @("backend", "backend\data", "frontend", "frontend\src", "frontend\src\components", "frontend\public")
foreach ($d in $dirs) {
    $path = Join-Path $root $d
    if (-Not (Test-Path $path)) {
        New-Item -ItemType Directory -Path $path | Out-Null
    }
}

# ========== backend/package.json ==========
$backendPkg = @{
    name = "genai-backend"
    version = "1.0.0"
    main = "server.js"
    scripts = @{
        start = "node server.js"
        dev = "nodemon server.js"
    }
    dependencies = @{
        express = "^4.18.2"
        axios = "^1.4.0"
        body-parser = "^1.20.2"
        cors = "^2.8.5"
        uuid = "^9.0.0"
    }
    devDependencies = @{
        nodemon = "^2.0.22"
    }
}
$backendPkg | ConvertTo-Json -Depth 10 | Out-File -FilePath (Join-Path $root "backend\package.json") -Encoding utf8

# ========== backend/data/characters.json ==========
$characters = @(
    @{ id = 1; name = "Ranni the Witch"; faction="Carian Royalty"; role="Quest Giver"; abilities=@("Spirit Summoning","Dark Moon Magic"); lore="Mysterious witch tied to the fate of the world." },
    @{ id = 2; name = "General Radahn"; faction="Demigod"; role="Boss"; abilities=@("Gravity Magic","Colossal Strength"); lore="A legendary general who wields gravity in battle." },
    @{ id = 3; name = "Melina"; faction="Finger Maiden"; role="Guide"; abilities=@("Level Up","Summon Flame"); lore="A guide who appears to the Tarnished to aid them." }
)
$characters | ConvertTo-Json -Depth 5 | Out-File -FilePath (Join-Path $root "backend\data\characters.json") -Encoding utf8

# ========== backend/server.js ==========
$serverJs = @"
const express = require('express');
const bodyParser = require('body-parser');
const axios = require('axios');
const fs = require('fs');
const path = require('path');
const cors = require('cors');
const { v4: uuidv4 } = require('uuid');

const app = express();
app.use(bodyParser.json({limit: '10mb'}));
app.use(cors());

const PORT = process.env.PORT || 4000;
const OLLAMA_URL = process.env.OLLAMA_URL || 'http://localhost:11434/api';

// Simple local "knowledge base" (file-backed)
const CHAR_DB_PATH = path.join(__dirname, 'data', 'characters.json');
let characters = [];
try {
    const raw = fs.readFileSync(CHAR_DB_PATH, 'utf8');
    characters = JSON.parse(raw);
} catch (err) {
    console.error('Could not load character DB:', err.message);
    characters = [];
}

// Utility: simple keyword score retrieval across stored documents/chunks
function scoreText(query, text) {
    if (!text) return 0;
    query = query.toLowerCase();
    text = text.toLowerCase();
    const qWords = Array.from(new Set(query.split(/\\W+/).filter(Boolean)));
    let score = 0;
    for (const w of qWords) {
        if (text.includes(w)) score += 1;
    }
    return score;
}

// Tool: search characters DB
function searchCharacters(query, topK = 3) {
    const scored = characters.map(c => ({...c, score: scoreText(query, c.name + ' ' + c.lore + ' ' + (c.abilities||[]).join(' '))}));
    scored.sort((a,b) => b.score - a.score);
    return scored.filter(s => s.score > 0).slice(0, topK);
}

// Tool: summarize text by asking Ollama
async function summarizeWithModel(text, model='llama3') {
    try {
        const resp = await axios.post(\`\${OLLAMA_URL}/generate\`, {
            model,
            prompt: "Summarize the following text in 3 short bullets:\\n\\n" + text,
            stream: false
        }, { timeout: 120000 });
        if (resp.data && resp.data.output) {
            return resp.data.output;
        }
        // fallback: check 'text' field
        return resp.data;
    } catch (err) {
        console.error('Summarize call failed:', err.message);
        throw err;
    }
}

// Tool: call Ollama chat
async function callChatModel(messages = [], model='llama3') {
    // Ollama accepts /chat with messages array
    try {
        const resp = await axios.post(\`\${OLLAMA_URL}/chat\`, { model, messages, stream:false }, { timeout: 120000 });
        // The response shape can vary; try to extract reply text robustly
        if (resp.data && resp.data.output) {
            return resp.data.output;
        }
        if (resp.data && resp.data.choices && resp.data.choices[0]) {
            return resp.data.choices[0].message?.content || resp.data.choices[0].text;
        }
        return JSON.stringify(resp.data).slice(0,1000);
    } catch (err) {
        console.error('callChatModel error:', err.message);
        throw err;
    }
}

// ========== API: simple endpoints ==========

// Health
app.get('/api/health', (req, res) => {
    res.json({ status: 'ok', ollamaUrl: OLLAMA_URL });
});

// List characters
app.get('/api/characters', (req, res) => {
    res.json(characters);
});

// Simple DB search endpoint (tool for agent)
app.post('/api/search', (req, res) => {
    const { q } = req.body;
    if (!q) return res.status(400).json({ error: 'q required' });
    const results = searchCharacters(q, 5);
    res.json({ query: q, results });
});

// Summarize endpoint (calls model)
app.post('/api/summarize', async (req, res) => {
    const { text, model } = req.body;
    if (!text) return res.status(400).json({ error: 'text required' });
    try {
        const summary = await summarizeWithModel(text, model || 'llama3');
        res.json({ summary });
    } catch (err) {
        res.status(500).json({ error: err.message });
    }
});

// Agent endpoint: orchestrates - tools: search, summarize, answer
app.post('/api/agent', async (req, res) => {
    const { query, model } = req.body;
    if (!query) return res.status(400).json({ error: 'query required' });
    // 1) Search local DB
    const hits = searchCharacters(query, 4);
    // 2) Build context
    let context = '';
    hits.forEach((h, i) => {
        context += `Source ${i+1}: ${h.name}\\nRole: ${h.role}\\nFaction: ${h.faction}\\nAbilities: ${h.abilities.join(', ')}\\nLore: ${h.lore}\\n---\\n`;
    });
    if (!context) {
        context = 'No local DB results matched the query.';
    }
    // 3) Create a planning prompt for the model (few-shot)
    const planningPrompt = [
        { role: 'system', content: 'You are EldenRing-AI, a helpful assistant that strictly bases answers on provided context. If no context is relevant, say you do not know. Provide short, clear answers and when useful give 2-3 suggestions (how to find out more).' },
        { role: 'user', content: `Context:\\n${context}\\nUser question: ${query}\\nAnswer in <= 200 words and list which sources you used by name.` }
    ];
    try {
        const modelReply = await callChatModel(planningPrompt, model || 'llama3');
        // 4) Optionally postprocess: include hits as sources
        const sources = hits.map(h => ({ id: h.id, name: h.name }));
        return res.json({ answer: modelReply, sources });
    } catch (err) {
        return res.status(500).json({ error: err.message });
    }
});

// Endpoint for file uploads (simple text extraction)
// We'll accept base64 text files and store them in a lightweight store for keyword search
const UPLOADS_DIR = path.join(__dirname, 'uploads');
if (!fs.existsSync(UPLOADS_DIR)) fs.mkdirSync(UPLOADS_DIR);
let docStore = []; // {id, name, text}

app.post('/api/upload', (req, res) => {
    const { name, text } = req.body;
    if (!name || !text) return res.status(400).json({ error: 'name and text required' });
    const id = uuidv4();
    const filepath = path.join(UPLOADS_DIR, id + '.txt');
    fs.writeFileSync(filepath, text, 'utf8');
    docStore.push({ id, name, text });
    res.json({ ok: true, id });
});

// Search uploaded docs (RAG style)
app.post('/api/docsearch', (req, res) => {
    const { q } = req.body;
    if (!q) return res.status(400).json({ error: 'q required' });
    const scored = docStore.map(d => ({...d, score: scoreText(q, d.text)}));
    scored.sort((a,b) => b.score - a.score);
    res.json({ results: scored.slice(0,5) });
});

app.use(express.static(path.join(__dirname, '..', 'frontend', 'dist')));

// Start
app.listen(PORT, () => {
    console.log('GenAI backend listening on port', PORT);
    console.log('Ollama URL:', OLLAMA_URL);
});
"@
$serverJs | Out-File -FilePath (Join-Path $root "backend\server.js") -Encoding utf8

# ========== frontend/package.json ==========
$frontendPkg = @{
    name = "genai-frontend"
    version = "1.0.0"
    private = $true
    scripts = @{
        dev = "vite"
        build = "vite build"
        preview = "vite preview --port 5174"
    }
    dependencies = @{
        react = "^18.2.0"
        "react-dom" = "^18.2.0"
        axios = "^1.4.0"
        "clsx" = "^1.2.1"
        "framer-motion" = "^10.12.16"
    }
    devDependencies = @{
        vite = "^5.0.0"
        "@vitejs/plugin-react" = "^4.0.0"
        tailwindcss = "^4.0.0"
        autoprefixer = "^10.4.14"
        postcss = "^8.4.24"
    }
}
$frontendPkg | ConvertTo-Json -Depth 10 | Out-File -FilePath (Join-Path $root "frontend\package.json") -Encoding utf8

# ========== frontend/vite config ==========
$vite = @"
import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'

// https://vitejs.dev/config/
export default defineConfig({
  plugins: [react()],
  server: {
    port: 5173
  }
})
"@
$vite | Out-File -FilePath (Join-Path $root "frontend\vite.config.js") -Encoding utf8

# ========== frontend/index.html ==========
$indexHtml = @"
<!doctype html>
<html>
  <head>
    <meta charset='utf-8' />
    <meta name='viewport' content='width=device-width, initial-scale=1.0' />
    <title>EldenRing GenAI Companion</title>
  </head>
  <body>
    <div id='root'></div>
    <script type='module' src='/src/main.jsx'></script>
  </body>
</html>
"@
$indexHtml | Out-File -FilePath (Join-Path $root "frontend\index.html") -Encoding utf8

# ========== frontend/src/main.jsx and App.jsx (single-file app) ==========
$mainJsx = @"
import React from 'react'
import { createRoot } from 'react-dom/client'
import App from './App'
import './styles.css'

createRoot(document.getElementById('root')).render(<App />)
"@
$mainJsx | Out-File -FilePath (Join-Path $root "frontend\src\main.jsx") -Encoding utf8

# Long App.jsx with UI, chat, agent orchestration, file upload etc.
$appJsx = @"
import React, { useEffect, useState, useRef } from 'react';
import axios from 'axios';
import { motion } from 'framer-motion';

/*
  App.jsx - Main frontend app
  - Chat UI that talks to backend /api/agent
  - Upload text files to backend (simple RAG)
  - Search characters
  - Pretty UI with simple animations
*/

// Backend base URL
const API = process.env.REACT_APP_API_URL || 'http://localhost:4000/api';

function humanTime() {
  return new Date().toLocaleTimeString();
}

export default function App() {
  const [characters, setCharacters] = useState([]);
  const [query, setQuery] = useState('');
  const [chat, setChat] = useState([]);
  const [loading, setLoading] = useState(false);
  const [uploadText, setUploadText] = useState('');
  const [uploadedDocs, setUploadedDocs] = useState([]);
  const [docSearchResults, setDocSearchResults] = useState([]);
  const [themeDark, setThemeDark] = useState(true);
  const endRef = useRef(null);

  useEffect(() => {
    fetchCharacters();
    setChat([{ role: 'system', text: 'Welcome to EldenRing GenAI Companion. Ask about characters, lore, or request builds.' }]);
  }, []);

  useEffect(() => {
    endRef.current?.scrollIntoView({ behavior: 'smooth' });
  }, [chat]);

  async function fetchCharacters() {
    try {
      const res = await axios.get(API + '/characters');
      setCharacters(res.data || []);
    } catch (err) {
      console.error('Could not load characters', err);
    }
  }

  async function handleAgentQuery(q) {
    if (!q) return;
    setLoading(true);
    setChat(prev => [...prev, { role: 'user', text: q, time: humanTime() }]);
    try {
      const res = await axios.post(API + '/agent', { query: q });
      const answer = res.data?.answer || 'No response';
      const sources = res.data?.sources || [];
      setChat(prev => [...prev, { role: 'assistant', text: answer, sources, time: humanTime() }]);
    } catch (err) {
      console.error('Agent error', err);
      setChat(prev => [...prev, { role: 'assistant', text: 'Agent failed: ' + (err.message||''), time: humanTime() }]);
    } finally {
      setLoading(false);
    }
  }

  async function handleUpload() {
    if (!uploadText || uploadText.trim().length === 0) return alert('Enter some text to upload (or paste a document).');
    try {
      const res = await axios.post(API + '/upload', { name: 'pasted-doc-' + Date.now(), text: uploadText });
      if (res.data?.ok) {
        setUploadedDocs(prev => [...prev, { id: res.data.id, name: 'pasted-doc' }]);
        setUploadText('');
        alert('Uploaded!');
      }
    } catch (err) {
      console.error('Upload failed', err);
      alert('Upload failed: ' + (err.message||''));
    }
  }

  async function handleDocSearch(q) {
    if (!q) return;
    try {
      const res = await axios.post(API + '/docsearch', { q });
      setDocSearchResults(res.data?.results || []);
    } catch (err) {
      console.error('Doc search failed', err);
    }
  }

  // Small helper: ask agent with a "persona"
  async function askGuide(q) {
    const personaQ = "You are an in-world guide. Answer the question as an NPC offering practical tips. Q: " + q;
    handleAgentQuery(personaQ);
  }

  return (
    <div className={\`app-root \${themeDark ? 'dark' : 'light'}\`}>
      <header className='topbar'>
        <div className='brand'>EldenRing • GenAI Companion</div>
        <div className='top-actions'>
          <button onClick={() => setThemeDark(d => !d)} className='btn small'>{themeDark ? '☾ Dark' : '☀ Light'}</button>
        </div>
      </header>

      <div className='layout'>
        <aside className='sidebar'>
          <section className='card'>
            <h3>Characters</h3>
            <div className='list'>
              {characters.map(c => (
                <div key={c.id} className='list-item'>
                  <div>
                    <div className='name'>{c.name}</div>
                    <div className='sub'>{c.role} • {c.faction}</div>
                  </div>
                  <div>
                    <button className='btn tiny' onClick={() => handleAgentQuery('Tell me about ' + c.name)}>Ask</button>
                  </div>
                </div>
              ))}
            </div>
          </section>

          <section className='card'>
            <h3>Upload text (RAG)</h3>
            <textarea value={uploadText} onChange={e=>setUploadText(e.target.value)} placeholder='Paste text or document content here' />
            <div style={{display:'flex', gap:8, marginTop:8}}>
              <button className='btn' onClick={handleUpload}>Upload</button>
              <button className='btn ghost' onClick={()=>setUploadText('')}>Clear</button>
            </div>
          </section>

          <section className='card'>
            <h3>Doc Search</h3>
            <input placeholder='Search uploaded docs...' onBlur={(e)=>handleDocSearch(e.target.value)} />
            <div className='list small'>
              {docSearchResults.map(d => (
                <div className='list-item' key={d.id}>
                  <div>
                    <div className='name'>{d.name} <span className='muted'>({d.score})</span></div>
                    <div className='sub'>{d.text?.slice(0,80)}...</div>
                  </div>
                  <div><button className='btn tiny' onClick={()=>handleAgentQuery('Based on this doc: ' + (d.text.slice(0,400)) + '\\n\\nQuestion: What is a quick summary?')}>Summarize</button></div>
                </div>
              ))}
            </div>
          </section>

        </aside>

        <main className='main'>
          <div className='chat'>
            {chat.map((m, idx) => (
              <motion.div key={idx} initial={{opacity:0, y:6}} animate={{opacity:1,y:0}} className={\`chat-msg \${m.role}\`}>
                <div className='meta'>{m.role} • <span className='time'>{m.time}</span></div>
                <div className='text' dangerouslySetInnerHTML={{__html: linkify(m.text || m)}} />
                {m.sources && m.sources.length > 0 && (
                  <div className='sources'>Sources: {m.sources.map(s => s.name || s).join(', ')}</div>
                )}
              </motion.div>
            ))}
            <div ref={endRef} />
          </div>

          <div className='composer'>
            <input placeholder='Ask the Elden Ring AI (e.g., "How to beat Radahn?")' value={query} onChange={e=>setQuery(e.target.value)} onKeyDown={e => { if (e.key === 'Enter') handleAgentQuery(query); }} />
            <div style={{display:'flex', gap:8, marginTop:8}}>
              <button className='btn' onClick={()=>handleAgentQuery(query)} disabled={loading}>{loading ? 'Thinking...' : 'Ask AI'}</button>
              <button className='btn ghost' onClick={()=>askGuide(query)}>Ask as Guide</button>
            </div>
          </div>
        </main>
      </div>

      <footer className='footer'>
        <div>Local Ollama LLM (port 11434) • Backend proxy @ http://localhost:4000</div>
      </footer>
    </div>
  );
}

// small helper to turn URLs into links
function linkify(text) {
  if (!text) return '';
  return text.replace(/(https?:\\/\\/[^\\s]+)/g, '<a target=\"_blank\" href=\"$1\">$1</a>');
}
"@
$appJsx | Out-File -FilePath (Join-Path $root "frontend\src\App.jsx") -Encoding utf8

# ========== frontend/src/styles.css ==========
$css = @"
:root{
  --bg:#0b1020; --card:#0f1724; --muted:#9aa4bf; --accent:#7dd3fc;
}
body{ margin:0; font-family:Inter, ui-sans-serif, system-ui, -apple-system, 'Segoe UI', Roboto, 'Helvetica Neue', Arial; background:linear-gradient(180deg,#020617, #07102a); color:#e6eef8; height:100vh;}
.app-root{ display:flex; flex-direction:column; min-height:100vh;}
.topbar{ display:flex; justify-content:space-between; align-items:center; padding:14px 24px; border-bottom:1px solid rgba(255,255,255,0.04)}
.brand{ font-weight:700; font-size:18px; letter-spacing:0.4px;}
.layout{ display:flex; flex:1; gap:20px; padding:20px;}
.sidebar{ width:320px; display:flex; flex-direction:column; gap:16px;}
.card{ background:linear-gradient(180deg, rgba(255,255,255,0.02), rgba(255,255,255,0.01)); padding:12px; border-radius:12px; box-shadow: 0 8px 30px rgba(2,6,23,0.6); border:1px solid rgba(255,255,255,0.03);}
.list{ display:flex; flex-direction:column; gap:8px; max-height:320px; overflow:auto; padding-right:6px;}
.list-item{ display:flex; justify-content:space-between; align-items:center; padding:8px; border-radius:8px;}
.name{ font-weight:600;}
.sub{ font-size:12px; color:var(--muted); margin-top:4px;}
.btn{ background:linear-gradient(180deg,#1f2937,#111827); border:1px solid rgba(255,255,255,0.04); padding:8px 12px; border-radius:8px; color:#e6eef8; cursor:pointer;}
.btn.ghost{ background:transparent; border:1px dashed rgba(255,255,255,0.03); }
.btn.small{ padding:6px 8px; font-size:13px;}
.btn.tiny{ padding:6px 8px; font-size:12px;}

.main{ flex:1; display:flex; flex-direction:column; gap:12px;}
.chat{ flex:1; overflow:auto; padding:18px; display:flex; flex-direction:column; gap:12px;}
.chat-msg{ max-width:900px; padding:12px 14px; border-radius:10px; background:linear-gradient(180deg, rgba(255,255,255,0.02), rgba(255,255,255,0.01)); border:1px solid rgba(255,255,255,0.03);}
.chat-msg.user{ align-self:flex-end; background:linear-gradient(180deg,#07203a,#041728); }
.chat-msg.assistant{ align-self:flex-start; }
.meta{ font-size:12px; color:var(--muted); margin-bottom:6px;}
.text{ font-size:15px; line-height:1.4; color:#d9eaf7;}
.sources{ font-size:12px; color:var(--muted); margin-top:8px;}
.composer{ padding:12px; border-top:1px solid rgba(255,255,255,0.03); display:flex; flex-direction:column; gap:8px;}
.composer input{ padding:12px; border-radius:10px; border:1px solid rgba(255,255,255,0.03); background:transparent; color:inherit; }
.footer{ padding:10px 20px; font-size:12px; color:var(--muted); border-top:1px solid rgba(255,255,255,0.03); }
textarea{ width:100%; min-height:100px; background:transparent; color:inherit; border:1px solid rgba(255,255,255,0.03); padding:8px; border-radius:8px;}
input{ background:transparent; color:inherit; border:1px solid rgba(255,255,255,0.03); padding:8px; border-radius:8px;}

"
$css | Out-File -FilePath (Join-Path $root "frontend\src\styles.css") -Encoding utf8

# ========== frontend/public/favicon (tiny placeholder) ==========
$ico = "<svg xmlns='http://www.w3.org/2000/svg' width='64' height='64'><rect width='64' height='64' rx='12' fill='#0ea5a1' /></svg>"
$ico | Out-File -FilePath (Join-Path $root "frontend\public\favicon.svg") -Encoding utf8

Write-Host "Files created. Installing npm packages (backend and frontend)..." -ForegroundColor Green

# Install backend deps
Push-Location (Join-Path $root "backend")
if (Get-Command npm -ErrorAction SilentlyContinue) {
    npm install
} else {
    Write-Host "npm not found in PATH. Please install Node.js and run 'npm install' in backend and frontend directories manually." -ForegroundColor Yellow
}
Pop-Location

# Install frontend deps
Push-Location (Join-Path $root "frontend")
if (Get-Command npm -ErrorAction SilentlyContinue) {
    npm install
} else {
    Write-Host "npm not found in PATH. Please install Node.js and run 'npm install' in backend and frontend directories manually." -ForegroundColor Yellow
}
Pop-Location

Write-Host "Setup complete. Next steps:" -ForegroundColor Cyan
Write-Host "1) Start Ollama (desktop or 'ollama serve') and pull a model, e.g., 'ollama pull llama3'." -ForegroundColor White
Write-Host "2) In one terminal: cd backend; npm run start" -ForegroundColor White
Write-Host "3) In another terminal: cd frontend; npm run dev (then open http://localhost:5173)" -ForegroundColor White
Write-Host "4) Use the UI to ask questions, upload docs, and interact with the agent." -ForegroundColor White
