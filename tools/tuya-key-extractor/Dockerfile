FROM python:3.12-slim

WORKDIR /app

COPY repo/requirements.txt /app/requirements.txt
RUN pip install --no-cache-dir -r /app/requirements.txt

COPY repo/ /app/

CMD ["python", "print-local-keys.py"]
