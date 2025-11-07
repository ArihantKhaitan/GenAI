# agentic_server.py
"""
Agentic GenAI Server (Ollama-backed) - single-file application

- FastAPI server exposing endpoints to interact with a ReAct-style agent.
- Uses local Ollama HTTP API (default: http://localhost:11434/api).
- Default model: llama3 (change via OLLAMA_MODEL env var or DEFAULT_MODEL).
- Stores uploaded text docs under ./uploads and uses a simple keyword retriever for RAG.
- Tools: character DB search, doc search, summarize (via LLM), calculator, mocked web search.
- Agentic loop: ask LLM to plan -> execute tools -> observe -> repeat -> final answer.
"""

from __future__ import annotations

import os
import json
import uuid
import time
import re
import math
from pathlib import Path
from typing import List, Dict, Any, Optional

import requests
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel
from fastapi.middleware.cors import CORSMiddleware
import uvicorn

# ---------- Configuration ----------
DEFAULT_HOST = "0.0.0.0"
DEFAULT_PORT = 4000

OLLAMA_BASE = os.environ.get("OLLAMA_URL", "http://localhost:11434/api")
DEFAULT_MODEL = os.environ.get("OLLAMA_MODEL", "llama3")

# Directories
ROOT_DIR = Path(__file__).parent.resolve()
UPLOADS_DIR = ROOT_DIR / "uploads"
DATA_DIR = ROOT_DIR / "data"
CHAR_DB_FILE = DATA_DIR / "characters.json"
MEMORY_FILE = DATA_DIR / "memory.json"

UPLOADS_DIR.mkdir(parents=True, exist_ok=True)
DATA_DIR.mkdir(parents=True, exist_ok=True)


# ---------- Utilities ----------
def now_ts() -> int:
    return int(time.time())


def safe_read_json(path: Path, default: Any):
    try:
        with open(path, "r", encoding="utf8") as f:
            return json.load(f)
    except Exception:
        return default


def safe_write_json(path: Path, obj: Any):
    with open(path, "w", encoding="utf8") as f:
        json.dump(obj, f, indent=2, ensure_ascii=False)


# ---------- Sample Character DB ----------
SAMPLE_CHARACTERS = [
    {
        "id": 1,
        "name": "Ranni the Witch",
        "faction": "Carian Royalty",
        "role": "Quest Giver",
        "abilities": ["Spirit Summoning", "Dark Moon Magic"],
        "lore": "Mysterious witch tied to the fate of the world, linked to moon rituals and prophecy."
    },
    {
        "id": 2,
        "name": "General Radahn",
        "faction": "Demigod",
        "role": "Boss",
        "abilities": ["Gravity Magic", "Colossal Strength"],
        "lore": "Legendary general who uses gravity powers and commands powerful mounted armies."
    },
    {
        "id": 3,
        "name": "Melina",
        "faction": "Finger Maiden",
        "role": "Guide",
        "abilities": ["Level Up", "Summon Flame"],
        "lore": "A quiet guide who helps the Tarnished traverse the Lands Between and ascend."
    }
]

if not CHAR_DB_FILE.exists():
    safe_write_json(CHAR_DB_FILE, SAMPLE_CHARACTERS)

CHARACTERS = safe_read_json(CHAR_DB_FILE, SAMPLE_CHARACTERS)

# ---------- In-memory doc store and memory ----------
# doc_store entries: {id, name, text, ts}
DOC_STORE: List[Dict[str, Any]] = []
# MEMORY: session_id -> list of {role, text, ts}
MEMORY: Dict[str, List[Dict[str, Any]]] = safe_read_json(MEMORY_FILE, {})


# ---------- Ollama communication helpers ----------
OLLAMA_GENERATE_ENDPOINT = f"{OLLAMA_BASE}/generate"
OLLAMA_CHAT_ENDPOINT = f"{OLLAMA_BASE}/chat"


def call_ollama_generate(prompt: str, model: str = DEFAULT_MODEL, timeout: int = 60) -> str:
    """
    Call Ollama /generate and return extracted textual output.
    """
    payload = {"model": model, "prompt": prompt, "stream": False}
    try:
        resp = requests.post(OLLAMA_GENERATE_ENDPOINT, json=payload, timeout=timeout)
    except requests.RequestException as e:
        raise RuntimeError(f"Failed to reach Ollama generate endpoint: {e}")

    if resp.status_code != 200:
        raise RuntimeError(f"Ollama generate returned status {resp.status_code}: {resp.text}")

    data = resp.json()

    # Try to extract the textual content in several known shapes
    # 1) {"output": "..."} or {"output": [ ... ]}
    if isinstance(data, dict):
        if "output" in data:
            out = data["output"]
            if isinstance(out, str):
                return out
            if isinstance(out, list) and len(out) > 0:
                first = out[0]
                if isinstance(first, dict) and "content" in first:
                    content = first["content"]
                    if isinstance(content, list):
                        texts = []
                        for c in content:
                            if isinstance(c, dict) and "text" in c:
                                texts.append(c["text"])
                            elif isinstance(c, str):
                                texts.append(c)
                        return "\n".join(texts)
                    elif isinstance(content, str):
                        return content
                elif isinstance(first, str):
                    return first
        if "choices" in data and isinstance(data["choices"], list) and len(data["choices"]) > 0:
            c0 = data["choices"][0]
            if isinstance(c0, dict):
                if "text" in c0 and isinstance(c0["text"], str):
                    return c0["text"]
                if "message" in c0 and isinstance(c0["message"], dict):
                    msg = c0["message"]
                    if "content" in msg:
                        return msg["content"]
    # Fallback: stringify
    return json.dumps(data, ensure_ascii=False)[:2000]


def call_ollama_chat(messages: List[Dict[str, str]], model: str = DEFAULT_MODEL, timeout: int = 60) -> str:
    """
    Call Ollama /chat with messages [{'role':'user','content':'...'}, ...]
    """
    payload = {"model": model, "messages": messages, "stream": False}
    try:
        resp = requests.post(OLLAMA_CHAT_ENDPOINT, json=payload, timeout=timeout)
    except requests.RequestException as e:
        raise RuntimeError(f"Failed to reach Ollama chat endpoint: {e}")

    if resp.status_code != 200:
        raise RuntimeError(f"Ollama chat returned status {resp.status_code}: {resp.text}")

    data = resp.json()
    if isinstance(data, dict):
        if "output" in data:
            out = data["output"]
            if isinstance(out, str):
                return out
            if isinstance(out, list) and len(out) > 0:
                first = out[0]
                if isinstance(first, dict) and "content" in first:
                    content = first["content"]
                    if isinstance(content, list):
                        texts = []
                        for c in content:
                            if isinstance(c, dict) and "text" in c:
                                texts.append(c["text"])
                            elif isinstance(c, str):
                                texts.append(c)
                        return "\n".join(texts)
                    elif isinstance(content, str):
                        return content
                if isinstance(first, str):
                    return first
        if "choices" in data and isinstance(data["choices"], list) and len(data["choices"]) > 0:
            c0 = data["choices"][0]
            if isinstance(c0, dict):
                msg = c0.get("message") or c0.get("text") or c0
                if isinstance(msg, dict):
                    return msg.get("content") or str(msg)
                if isinstance(msg, str):
                    return msg
    # fallback
    return json.dumps(data, ensure_ascii=False)[:2000]


# ---------- Tools ----------

def score_text_simple(query: str, text: str) -> int:
    if not text:
        return 0
    qwords = [w for w in re.split(r"\W+", query.lower()) if w]
    if not qwords:
        return 0
    t = text.lower()
    score = 0
    for w in qwords:
        if w in t:
            score += 1
    return score


def search_characters(query: str, top_k: int = 5) -> List[Dict[str, Any]]:
    scored = []
    for c in CHARACTERS:
        combined = " ".join([c.get("name", ""), c.get("lore", ""), " ".join(c.get("abilities", []))])
        s = score_text_simple(query, combined)
        scored.append({"character": c, "score": s})
    scored.sort(key=lambda x: x["score"], reverse=True)
    results = [x["character"] for x in scored if x["score"] > 0][:top_k]
    return results


def ingest_text_document(name: str, text: str) -> Dict[str, Any]:
    doc_id = str(uuid.uuid4())
    doc = {"id": doc_id, "name": name, "text": text, "ts": now_ts()}
    DOC_STORE.append(doc)
    filename = UPLOADS_DIR / f"{doc_id}.txt"
    with open(filename, "w", encoding="utf8") as f:
        f.write(text)
    return doc


def doc_search(query: str, top_k: int = 5) -> List[Dict[str, Any]]:
    scored = []
    for d in DOC_STORE:
        s = score_text_simple(query, d.get("text", ""))
        scored.append({"doc": d, "score": s})
    scored.sort(key=lambda x: x["score"], reverse=True)
    results = [x["doc"] for x in scored if x["score"] > 0][:top_k]
    return results


def summarize_text(text: str, model: str = DEFAULT_MODEL) -> str:
    prompt_lines = [
        "You are a concise summarizer. Produce up to 4 short bullets summarizing the content below.",
        "",
        "CONTENT:",
        text[:12000],  # limit prompt size
        "",
        "Return bullets only."
    ]
    prompt = "\n".join(prompt_lines)
    return call_ollama_generate(prompt, model=model, timeout=120)


def safe_calculate(expr: str) -> str:
    # very conservative evaluator
    if not expr:
        return "No expression provided."
    # reject letters and suspicious chars
    if re.search(r"[A-Za-z;`$\\]", expr):
        return "Calculator refuses: unsafe expression."
    try:
        allowed = {"sqrt": math.sqrt, "pow": pow, "abs": abs, "round": round}
        value = eval(expr, {"__builtins__": {}}, allowed)
        return str(value)
    except Exception as e:
        return f"Calc error: {e}"


def mocked_web_search(query: str, top_k: int = 3) -> List[Dict[str, str]]:
    snippets = []
    for i in range(top_k):
        snippets.append({
            "title": f"Simulated result {i+1} for '{query}'",
            "snippet": f"Simulated snippet {i+1} summarizing '{query}'. For live results integrate a web search tool.",
            "url": f"https://example.com/search?q={query.replace(' ', '+')}&r={i+1}"
        })
    return snippets


# ---------- Agent Planner / Executor (ReAct-like) ----------
MAX_AGENT_STEPS = 4

PLANNER_PROMPT_TEMPLATE = (
    "You are EldenAgent, an assistant that must answer the user's question using only available tools.\n"
    "Available tools:\n"
    "- search_characters(query)\n"
    "- doc_search(query)\n"
    "- summarize_text(text_or_docid)\n"
    "- safe_calculate(expression)\n"
    "- mocked_web_search(query)\n\n"
    "Given the USER QUESTION and CONTEXT, produce a short PLAN of steps to take.\n"
    "Each plan step should be one of the following forms exactly:\n"
    "CALL_TOOL(tool_name, tool_input)\n"
    "or\n"
    "RETURN(final answer text)\n\n"
    "Format:\nPLAN:\nStep 1: CALL_TOOL(tool_name, tool_input)\nStep 2: ...\nFinal: RETURN(answer)\n\n"
    "Context:\n{context}\n\n"
    "User question:\n{question}\n\n"
    "Keep plan short (1-4 steps). If you can answer directly from context, use RETURN(...) directly.\n"
)

# Tool execution mapping
def execute_tool_call(tool_name: str, tool_input: str, model: str = DEFAULT_MODEL) -> str:
    t = tool_name.strip().lower()
    if t.startswith("search_characters"):
        q = tool_input or ""
        hits = search_characters(q, top_k=5)
        if not hits:
            return "CHAR_SEARCH_RESULT: No results"
        parts = []
        for h in hits:
            abilities = ", ".join(h.get("abilities", []))
            parts.append(f"{h.get('name')} - {h.get('role','')}; Abilities: {abilities}; Lore: {h.get('lore','')}")
        return "CHAR_SEARCH_RESULT:\n" + "\n".join(parts)
    if t.startswith("doc_search"):
        q = tool_input or ""
        hits = doc_search(q, top_k=5)
        if not hits:
            return "DOC_SEARCH_RESULT: No results"
        parts = []
        for d in hits:
            snippet = d.get("text", "")[:400].replace("\n", " ")
            parts.append(f"{d.get('name')}: {snippet}...")
        return "DOC_SEARCH_RESULT:\n" + "\n".join(parts)
    if t.startswith("summarize_text"):
        arg = tool_input.strip()
        if arg.startswith("doc:"):
            docid = arg.split("doc:", 1)[1]
            doc = next((x for x in DOC_STORE if x["id"] == docid), None)
            if doc:
                s = summarize_text(doc["text"], model=model)
                return f"SUMMARY({doc.get('name')}):\n{s}"
            else:
                return f"SUMMARY: doc {docid} not found."
        else:
            # if short input, try searching docs then summarizing top
            if len(arg) < 60:
                hits = doc_search(arg, top_k=1)
                if hits:
                    s = summarize_text(hits[0]["text"], model=model)
                    return f"SUMMARY({hits[0].get('name')}):\n{s}"
                else:
                    return "SUMMARY: No suitable doc to summarize."
            else:
                s = summarize_text(arg, model=model)
                return "SUMMARY(text):\n" + s
    if t.startswith("safe_calculate"):
        expr = tool_input or ""
        return "CALC_RESULT: " + safe_calculate(expr)
    if t.startswith("mocked_web_search"):
        q = tool_input or ""
        res = mocked_web_search(q, top_k=3)
        parts = [f"{r['title']} -- {r['snippet']} ({r['url']})" for r in res]
        return "WEB_SEARCH_SNIPPETS:\n" + "\n".join(parts)
    return f"Unknown tool: {tool_name}"


def parse_plan(plan_text: str) -> List[Dict[str, str]]:
    """
    Parse the plan text returned by the planner into a list of actions.
    Each action is a dict with keys: type ('tool'|'return'|'note'), tool, input, answer.
    This parser is forgiving and supports several formats.
    """
    actions = []
    # Try to find the 'PLAN:' block
    plan = plan_text
    m = re.search(r"PLAN\s*:\s*(.*)", plan_text, flags=re.IGNORECASE | re.DOTALL)
    if m:
        plan = m.group(1)
    # iterate lines
    for line in plan.splitlines():
        line = line.strip()
        if not line:
            continue
        # Step n: CALL_TOOL(tool, input)
        call_match = re.search(r"CALL_TOOL\(([^,]+),\s*(.+)\)\s*$", line, flags=re.IGNORECASE)
        if call_match:
            tool = call_match.group(1).strip()
            tool_input = call_match.group(2).strip().strip('"').strip("'")
            actions.append({"type": "tool", "tool": tool, "input": tool_input})
            continue
        # RETURN(...)
        ret_match = re.search(r"RETURN\((.*)\)\s*$", line, flags=re.IGNORECASE)
        if ret_match:
            answer = ret_match.group(1).strip().strip('"').strip("'")
            actions.append({"type": "return", "answer": answer})
            continue
        # fallback heuristics: if line starts with "Step" and contains 'search' keywords
        if re.search(r"\b(search_characters|doc_search|summarize_text|safe_calculate|mocked_web_search)\b", line, flags=re.IGNORECASE):
            # try to split by whitespace
            parts = line.split()
            tool_name = parts[0]
            tool_input = " ".join(parts[1:]) if len(parts) > 1 else ""
            actions.append({"type": "tool", "tool": tool_name, "input": tool_input})
            continue
        # fallback: if it looks like an answer
        if line.lower().startswith("answer") or line.lower().startswith("return"):
            val = re.sub(r"^(answer|return)[:\-\s]*", "", line, flags=re.IGNORECASE)
            actions.append({"type": "return", "answer": val})
            continue
        # unknown -> note
        actions.append({"type": "note", "note": line})
    return actions


def run_agent(question: str, session_id: Optional[str] = None, model: str = DEFAULT_MODEL) -> Dict[str, Any]:
    """
    Run the agentic loop:
    - Build context (memory + initial local retrieval)
    - Ask the planner (LLM) for a plan
    - Execute tools in the plan, feed observations back to context
    - After iterations, produce final answer and sources
    """
    if session_id is None:
        session_id = "global"

    if session_id not in MEMORY:
        MEMORY[session_id] = []

    # Short memory context (last few assistant/user messages)
    mem_texts = [m["text"] for m in MEMORY[session_id][-6:]] if MEMORY.get(session_id) else []
    mem_context = "\n".join(mem_texts)

    # Initial retrievals
    initial_chars = search_characters(question, top_k=3)
    initial_docs = doc_search(question, top_k=3)

    context_parts = []
    if mem_context:
        context_parts.append("MEMORY:\n" + mem_context)
    if initial_chars:
        cp_lines = []
        for c in initial_chars:
            abilities = ", ".join(c.get("abilities", []))
            cp_lines.append(f"{c.get('name')} - {c.get('role','')}; Abilities: {abilities}; Lore: {c.get('lore','')}")
        cp = "\n".join(cp_lines)
        context_parts.append("CHAR_MATCHES:\n" + cp)
    if initial_docs:
        dp_lines = []
        for d in initial_docs:
            snippet = d.get("text", "")[:400].replace("\n", " ")
            dp_lines.append(f"{d.get('name')}: {snippet}...")
        dp = "\n".join(dp_lines)
        context_parts.append("DOC_MATCHES:\n" + dp)

    context = "\n\n".join(context_parts) if context_parts else "No local context available."

    trace: List[Dict[str, Any]] = []
    observations: List[Dict[str, Any]] = []
    final_answer: Optional[str] = None

    for iteration in range(1, MAX_AGENT_STEPS + 1):
        # Planner prompt with current context
        planner_prompt = PLANNER_PROMPT_TEMPLATE.format(context=context, question=question)
        try:
            plan_text = call_ollama_generate(planner_prompt, model=model, timeout=60)
        except Exception as e:
            raise RuntimeError(f"Planner call failed: {e}")

        actions = parse_plan(plan_text)

        step_trace = {"iteration": iteration, "plan_text": plan_text, "actions": []}

        for action in actions:
            if action.get("type") == "tool":
                tool_name = action.get("tool", "")
                tool_input = action.get("input", "") or question
                try:
                    obs_text = execute_tool_call(tool_name, tool_input, model=model)
                except Exception as e:
                    obs_text = f"Tool {tool_name} raised exception: {e}"

                # record observation and add to context
                observations.append({"tool": tool_name, "input": tool_input, "output": obs_text})
                context = context + "\n\n" + obs_text
                step_trace["actions"].append({"type": "tool", "tool": tool_name, "input": tool_input, "observation": obs_text})
            elif action.get("type") == "return":
                final_answer = action.get("answer")
                step_trace["actions"].append({"type": "return", "answer": final_answer})
                break
            else:
                # note or unknown
                step_trace["actions"].append({"type": "note", "note": action.get("note", "")})

        trace.append(step_trace)

        if final_answer:
            break

        # If no direct RETURN given, try to synthesize a final answer from observations
        if observations:
            last_obs_texts = "\n\n".join([o["output"] for o in observations[-6:]])
            answer_prompt = (
                "You are EldenAgent. Using ONLY the CONTEXT and OBSERVATIONS below, produce a concise final answer to the user's question.\n\n"
                "CONTEXT:\n"
                + context
                + "\n\nOBSERVATIONS:\n"
                + last_obs_texts
                + "\n\nUSER QUESTION: "
                + question
                + "\n\nIf you cannot confidently answer, say `I don't know` and suggest next steps."
            )
            try:
                candidate = call_ollama_generate(answer_prompt, model=model, timeout=60)
                if candidate and len(candidate.strip()) > 20:
                    final_answer = candidate.strip()
                    trace.append({"iteration": iteration, "final_candidate": final_answer})
                    break
            except Exception:
                # ignore and continue next iteration
                pass

    if not final_answer:
        final_answer = "I'm sorry — I couldn't confidently answer that. Provide more context or refine your question."

    # Sources: try to extract mentioned character names / doc names from observations
    sources = []
    seen_keys = set()
    for obs in observations:
        text = obs.get("output", "")
        for c in CHARACTERS:
            if c["name"].lower() in text.lower():
                key = ("character", c["name"])
                if key not in seen_keys:
                    seen_keys.add(key)
                    sources.append({"type": "character", "name": c["name"]})
        for d in DOC_STORE:
            if d["name"] in text or d["id"] in text:
                key = ("doc", d["id"])
                if key not in seen_keys:
                    seen_keys.add(key)
                    sources.append({"type": "doc", "id": d["id"], "name": d["name"]})

    # Save memory
    MEMORY.setdefault(session_id, [])
    MEMORY[session_id].append({"role": "user", "text": question, "ts": now_ts()})
    MEMORY[session_id].append({"role": "assistant", "text": final_answer, "ts": now_ts()})
    try:
        safe_write_json(MEMORY_FILE, MEMORY)
    except Exception:
        pass

    return {"answer": final_answer, "trace": trace, "sources": sources}


# ---------- FastAPI server ----------
app = FastAPI(title="Agentic GenAI Server (Ollama)", version="0.1")
app.add_middleware(CORSMiddleware, allow_origins=["*"], allow_methods=["*"], allow_headers=["*"])


class AgentRequest(BaseModel):
    question: str
    session_id: Optional[str] = "global"
    model: Optional[str] = DEFAULT_MODEL


class UploadRequest(BaseModel):
    name: str
    text: str


class SearchRequest(BaseModel):
    q: str
    top_k: Optional[int] = 5


@app.get("/api/health")
def health():
    return {"status": "ok", "ollama_base": OLLAMA_BASE, "model_default": DEFAULT_MODEL}


@app.get("/api/characters")
def api_characters():
    return {"count": len(CHARACTERS), "characters": CHARACTERS}


@app.post("/api/upload")
def api_upload(payload: UploadRequest):
    if not payload.name or not payload.text:
        raise HTTPException(status_code=400, detail="name and text required")
    doc = ingest_text_document(payload.name, payload.text)
    return {"ok": True, "id": doc["id"]}


@app.post("/api/docsearch")
def api_docsearch(payload: SearchRequest):
    results = doc_search(payload.q, top_k=payload.top_k or 5)
    return {"query": payload.q, "results": results}


@app.post("/api/search_characters")
def api_search_chars(payload: SearchRequest):
    results = search_characters(payload.q, top_k=payload.top_k or 5)
    return {"query": payload.q, "results": results}


@app.post("/api/summarize")
def api_summarize(payload: UploadRequest):
    if not payload.text:
        raise HTTPException(status_code=400, detail="text required")
    summary = summarize_text(payload.text, model=DEFAULT_MODEL)
    return {"summary": summary}


@app.post("/api/tools/websearch")
def api_websearch(payload: SearchRequest):
    res = mocked_web_search(payload.q, top_k=payload.top_k or 3)
    return {"query": payload.q, "results": res}


@app.post("/api/agent")
def api_agent(req: AgentRequest):
    if not req.question or not req.question.strip():
        raise HTTPException(status_code=400, detail="question required")
    try:
        out = run_agent(req.question.strip(), session_id=req.session_id or "global", model=req.model or DEFAULT_MODEL)
        return out
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))


# ---------- CLI helper ----------
def run_cli():
    print("Agentic AI CLI (Ollama-backed). Type 'exit' to quit.")
    session = "cli"
    while True:
        q = input("You: ").strip()
        if not q:
            continue
        if q.lower() in ("exit", "quit"):
            print("Bye")
            break
        try:
            out = run_agent(q, session_id=session)
            print("\n=== Agent Answer ===\n")
            print(out["answer"])
            print("\n=== Sources ===")
            for s in out.get("sources", []):
                print("-", s)
            print("\n=== Trace (last iteration) ===\n")
            if out.get("trace"):
                print(json.dumps(out["trace"][-1], indent=2, ensure_ascii=False))
        except Exception as e:
            print("Agent failed:", e)


# ---------- start ----------
if __name__ == "__main__":
    import argparse
    parser = argparse.ArgumentParser()
    parser.add_argument("--host", default=DEFAULT_HOST)
    parser.add_argument("--port", default=DEFAULT_PORT, type=int)
    parser.add_argument("--cli", action="store_true", help="Run CLI instead of server")
    args = parser.parse_args()
    if args.cli:
        run_cli()
    else:
        print(f"Starting Agentic GenAI Server on http://{args.host}:{args.port} (Ollama: {OLLAMA_BASE}, model: {DEFAULT_MODEL})")
        uvicorn.run("agentic_server:app", host=args.host, port=args.port, log_level="info", reload=False)
