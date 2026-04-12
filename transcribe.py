"""CLI script to transcribe audio files using faster-whisper."""

import argparse
import shutil
import subprocess
import sys
from pathlib import Path

import structlog
from faster_whisper import BatchedInferencePipeline, WhisperModel
from pydantic import BaseModel, field_validator
from tqdm import tqdm

log = structlog.get_logger()

SUPPORTED_FORMATS = {"mp3", "mp4", "wav", "m4a", "ogg", "flac", "webm", "mkv"}
VALID_MODELS = {"tiny", "base", "small", "medium", "large-v3"}
DEFAULT_MODEL = "medium"
DEFAULT_BEAM_SIZE = 10
DEFAULT_OUTPUT_DIR = Path("output")


class TranscriptionConfig(BaseModel):
    audio_file: Path
    output_file: Path
    language: str | None
    model: str
    beam_size: int
    vad_filter: bool
    device: str = "cpu"
    compute_type: str = "int8"

    @field_validator("audio_file")
    @classmethod
    def validate_audio_file(cls, v: Path) -> Path:
        if not v.exists():
            raise ValueError(f"Arquivo de áudio não encontrado: {v}")
        if v.suffix.lstrip(".").lower() not in SUPPORTED_FORMATS:
            raise ValueError(
                f"Formato não suportado: {v.suffix}. "
                f"Formatos aceitos: {', '.join(sorted(SUPPORTED_FORMATS))}"
            )
        return v

    @field_validator("model")
    @classmethod
    def validate_model(cls, v: str) -> str:
        if v not in VALID_MODELS:
            raise ValueError(
                f"Modelo inválido: {v}. Modelos disponíveis: {', '.join(sorted(VALID_MODELS))}"
            )
        return v


def build_output_path(audio_file: Path, output_arg: str | None) -> Path:
    """Determine the output file path from CLI args or default to output/<stem>.txt."""
    if output_arg:
        output = Path(output_arg)
        if output_arg.endswith("/") or output.is_dir():
            output.mkdir(parents=True, exist_ok=True)
            return output / f"{audio_file.stem}.txt"
        return output
    DEFAULT_OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    return DEFAULT_OUTPUT_DIR / f"{audio_file.stem}.txt"


def get_audio_duration(audio_file: Path) -> float | None:
    """Return audio duration in seconds using ffprobe, or None if unavailable."""
    if not shutil.which("ffprobe"):
        return None
    try:
        result = subprocess.run(
            [
                "ffprobe", "-v", "error",
                "-show_entries", "format=duration",
                "-of", "default=noprint_wrappers=1:nokey=1",
                str(audio_file),
            ],
            capture_output=True,
            text=True,
            timeout=10,
        )
        return float(result.stdout.strip())
    except Exception:
        return None


def transcribe(config: TranscriptionConfig) -> None:
    """Load model and transcribe the audio file, saving result to disk."""
    log.info(
        "Iniciando transcrição",
        audio=str(config.audio_file),
        model=config.model,
        beam_size=config.beam_size,
        vad_filter=config.vad_filter,
        language=config.language or "auto-detect",
    )

    duration = get_audio_duration(config.audio_file)
    if duration:
        log.info("Duração do áudio detectada", duracao=f"{int(duration // 60)}min {int(duration % 60)}s")

    model = WhisperModel(
        config.model,
        device=config.device,
        compute_type=config.compute_type,
    )
    log.info("Modelo carregado", model=config.model)

    if config.device == "cuda":
        log.info("Usando BatchedInferencePipeline (GPU)", batch_size=16)
        batched_model = BatchedInferencePipeline(model=model)
        segments, info = batched_model.transcribe(
            str(config.audio_file),
            language=config.language,
            beam_size=config.beam_size,
            vad_filter=config.vad_filter,
            batch_size=16,
        )
    else:
        segments, info = model.transcribe(
            str(config.audio_file),
            language=config.language,
            beam_size=config.beam_size,
            vad_filter=config.vad_filter,
            condition_on_previous_text=True,
        )

    log.info(
        "Detecção de idioma",
        language=info.language,
        probability=round(info.language_probability, 3),
    )

    config.output_file.parent.mkdir(parents=True, exist_ok=True)
    total_seconds = int(duration) if duration else None
    bar_format = (
        "{l_bar}{bar}| {n:.0f}/{total:.0f}s [{elapsed}<{remaining}]"
        if total_seconds
        else "{l_bar}{bar}| {n:.0f}s processados [{elapsed}]"
    )
    progress = tqdm(
        total=total_seconds,
        unit="s",
        unit_scale=True,
        desc="Transcrevendo",
        bar_format=bar_format,
    )
    with config.output_file.open("w", encoding="utf-8") as f:
        last_end = 0.0
        for segment in segments:
            line = f"[{segment.start:.2f}s -> {segment.end:.2f}s] {segment.text.strip()}"
            f.write(line + "\n")
            progress.update(segment.end - last_end)
            last_end = segment.end
    progress.close()

    log.info("Transcrição salva", output=str(config.output_file))


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Transcreve arquivos de áudio usando faster-whisper.",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog=f"Formatos suportados: {', '.join(sorted(SUPPORTED_FORMATS))}",
    )
    parser.add_argument("audio_file", help="Caminho para o arquivo de áudio")
    parser.add_argument(
        "--output", "-o",
        help="Caminho do arquivo de saída (padrão: output/<nome>.txt)",
    )
    parser.add_argument(
        "--language", "-l",
        default=None,
        help="Idioma do áudio, ex: pt, en (padrão: detecção automática)",
    )
    parser.add_argument(
        "--model", "-m",
        default=DEFAULT_MODEL,
        choices=sorted(VALID_MODELS),
        help=f"Modelo Whisper a usar (padrão: {DEFAULT_MODEL})",
    )
    parser.add_argument(
        "--beam-size",
        type=int,
        default=DEFAULT_BEAM_SIZE,
        help=f"Tamanho do beam search — maior = melhor qualidade (padrão: {DEFAULT_BEAM_SIZE})",
    )
    parser.add_argument(
        "--vad-filter",
        action="store_true",
        default=True,
        help="Filtra silêncio e ruído com Voice Activity Detection (padrão: ativado)",
    )
    parser.add_argument(
        "--no-vad-filter",
        action="store_false",
        dest="vad_filter",
        help="Desativa o filtro VAD",
    )
    parser.add_argument(
        "--device",
        default="cpu",
        choices=["cpu", "cuda"],
        help="Dispositivo de inferência (padrão: cpu)",
    )
    parser.add_argument(
        "--compute-type",
        default=None,
        help="Tipo de computação: int8, float16, float32 (padrão: int8 para cpu, float16 para cuda)",
    )
    return parser.parse_args()


def resolve_compute_type(device: str, compute_type_arg: str | None) -> str:
    """Choose compute type based on device if not explicitly set."""
    if compute_type_arg:
        return compute_type_arg
    return "float16" if device == "cuda" else "int8"


def main() -> None:
    structlog.configure(
        wrapper_class=structlog.make_filtering_bound_logger(20),  # INFO level
    )

    args = parse_args()
    audio_path = Path(args.audio_file)
    output_path = build_output_path(audio_path, args.output)
    compute_type = resolve_compute_type(args.device, args.compute_type)

    try:
        config = TranscriptionConfig(
            audio_file=audio_path,
            output_file=output_path,
            language=args.language,
            model=args.model,
            beam_size=args.beam_size,
            vad_filter=args.vad_filter,
            device=args.device,
            compute_type=compute_type,
        )
    except Exception as e:
        log.error("Configuração inválida", error=str(e))
        sys.exit(1)

    try:
        transcribe(config)
    except Exception as e:
        log.error("Erro durante a transcrição", error=str(e))
        sys.exit(1)


if __name__ == "__main__":
    main()
