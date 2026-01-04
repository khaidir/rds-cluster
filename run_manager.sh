#!/bin/bash

# Create virtual environment if it doesn't exist
if [ ! -d "venv" ]; then
    echo "Creating virtual environment..."
    python3 -m venv venv
fi

# Activate virtual environment
source venv/bin/activate

# Install dependencies
echo "Installing dependencies..."
python3 -m pip install --upgrade pip
python3 -m pip install -r manager/requirements.txt

# Run the management app
echo "Starting RDS Manager on http://localhost:8000"
export PYTHONPATH=$PYTHONPATH:$(pwd)
python3 -m uvicorn manager.app:app --host 0.0.0.0 --port 8000 --reload
