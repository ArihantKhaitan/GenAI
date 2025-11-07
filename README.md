# GenAI Agentic Server

A powerful agentic AI server built with FastAPI and Ollama, featuring a ReAct-style agent that can use tools, search documents, and interact with a character database. The project includes both a simple Flask web interface and a comprehensive FastAPI server with advanced agentic capabilities.

## 🚀 Features

- **Agentic AI Server**: ReAct-style agent that plans, executes tools, and synthesizes answers
- **Multiple Interfaces**: 
  - Simple Flask web UI (`app.py`)
  - Advanced FastAPI server with REST API (`agentic_server.py`)
  - CLI mode for interactive terminal use
- **Tool Integration**:
  - Character database search
  - Document search and retrieval (RAG)
  - Text summarization
  - Calculator
  - Web search (mocked, ready for real integration)
- **Memory & Context**: Session-based memory for conversation continuity
- **Document Upload**: Upload and search through text documents
- **Ollama Integration**: Works with local Ollama models (default: llama3)

## 📋 Prerequisites

- Python 3.8+
- [Ollama](https://ollama.ai/) installed and running locally
- Ollama model downloaded (e.g., `llama3`)

### Installing Ollama

1. Download and install Ollama from [https://ollama.ai/](https://ollama.ai/)
2. Pull a model:
   ```bash
   ollama pull llama3
   ```

## 🛠️ Installation

1. **Clone the repository**:
   ```bash
   git clone <your-repo-url>
   cd Genai
   ```

2. **Create a virtual environment** (recommended):
   ```bash
   python -m venv venv
   ```

3. **Activate the virtual environment**:
   - Windows:
     ```bash
     venv\Scripts\activate
     ```
   - Linux/Mac:
     ```bash
     source venv/bin/activate
     ```

4. **Install dependencies**:
   ```bash
   pip install -r requirements.txt
   ```

## 🎯 Usage

### Option 1: Simple Flask Web Interface

Run the simple web interface:
```bash
python app.py
```

Then open your browser to `http://localhost:5000`

### Option 2: Advanced FastAPI Server

Start the FastAPI server:
```bash
python agentic_server.py
```

Or with custom host/port:
```bash
python agentic_server.py --host 0.0.0.0 --port 4000
```

The server will be available at `http://localhost:4000`

#### API Endpoints

- `GET /api/health` - Health check
- `GET /api/characters` - List all characters
- `POST /api/upload` - Upload a text document
  ```json
  {
    "name": "document_name",
    "text": "document content..."
  }
  ```
- `POST /api/docsearch` - Search uploaded documents
  ```json
  {
    "q": "search query",
    "top_k": 5
  }
  ```
- `POST /api/search_characters` - Search character database
- `POST /api/summarize` - Summarize text
- `POST /api/agent` - Ask the agentic AI a question
  ```json
  {
    "question": "What is Ranni the Witch's role?",
    "session_id": "optional_session_id",
    "model": "llama3"
  }
  ```

### Option 3: CLI Mode

Run in interactive CLI mode:
```bash
python agentic_server.py --cli
```

## ⚙️ Configuration

### Environment Variables

- `OLLAMA_URL`: Ollama API base URL (default: `http://localhost:11434/api`)
- `OLLAMA_MODEL`: Default model to use (default: `llama3`)

Example:
```bash
export OLLAMA_URL=http://localhost:11434/api
export OLLAMA_MODEL=llama3
```

### Default Settings

- Server host: `0.0.0.0`
- Server port: `4000`
- Max agent steps: `4`
- Default model: `llama3`

## 📁 Project Structure

```
Genai/
├── app.py                 # Simple Flask web interface
├── agent.py               # Basic Ollama agent wrapper
├── agentic_server.py      # Advanced FastAPI server with agentic capabilities
├── requirements.txt       # Python dependencies
├── README.md             # This file
├── data/                 # Data directory
│   └── characters.json   # Character database
├── uploads/              # Uploaded documents storage
└── venv/                 # Virtual environment (not tracked in git)
```

## 🔧 How It Works

### Agentic Loop

The agent follows a ReAct-style pattern:

1. **Plan**: LLM generates a plan with tool calls
2. **Execute**: Tools are executed (search, calculate, etc.)
3. **Observe**: Results are fed back to the context
4. **Synthesize**: Final answer is generated from observations
5. **Repeat**: Up to 4 iterations if needed

### Tools Available

- `search_characters(query)`: Search the character database
- `doc_search(query)`: Search uploaded documents
- `summarize_text(text_or_docid)`: Summarize text or documents
- `safe_calculate(expression)`: Perform safe mathematical calculations
- `mocked_web_search(query)`: Simulated web search (ready for real API integration)

## 📝 Example Usage

### Upload a Document

```bash
curl -X POST http://localhost:4000/api/upload \
  -H "Content-Type: application/json" \
  -d '{"name": "my_doc", "text": "This is some content about AI..."}'
```

### Ask the Agent

```bash
curl -X POST http://localhost:4000/api/agent \
  -H "Content-Type: application/json" \
  -d '{"question": "Tell me about Ranni the Witch"}'
```

## 🧪 Development

### Running Tests

Currently, the project doesn't include automated tests. You can test the API endpoints using:

- The FastAPI interactive docs at `http://localhost:4000/docs`
- curl commands
- Postman or similar API tools

### Adding New Tools

To add a new tool:

1. Create a function in `agentic_server.py`
2. Add it to the `execute_tool_call()` function
3. Update the `PLANNER_PROMPT_TEMPLATE` to include the new tool

## 🤝 Contributing

Contributions are welcome! Please feel free to submit a Pull Request.

## 📄 License

This project is open source and available under the MIT License.

## 🙏 Acknowledgments

- Built with [Ollama](https://ollama.ai/) for local LLM inference
- Uses [FastAPI](https://fastapi.tiangolo.com/) for the API server
- Uses [Flask](https://flask.palletsprojects.com/) for the simple web interface

## 📞 Support

If you encounter any issues or have questions, please open an issue on the GitHub repository.

---

**Note**: Make sure Ollama is running before starting the server. The server will fail to connect if Ollama is not available at the configured URL.

