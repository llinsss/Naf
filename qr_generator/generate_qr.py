#!/usr/bin/env python3
"""
NafChain QR Code Generator
Generates serialized QR codes per pack, matching the tokenId computed in the smart contract.

Usage:
    pip install qrcode[pil] eth-hash pysha3 reportlab
    python generate_qr.py --batch BATCH-2024-001 --drug "Panadol Extra 500mg" --count 100 --out ./qr_output
"""

import argparse
import os
import hashlib
from pathlib import Path

import qrcode
from qrcode.image.styledpil import StyledPilImage
from qrcode.image.styles.moduledrawers import RoundedModuleDrawer
from PIL import Image, ImageDraw, ImageFont
from reportlab.pdfgen import canvas
from reportlab.lib.pagesizes import A4
from reportlab.lib.units import mm


def keccak256_packed_strings(s1: str, s2: str) -> str:
    """
    Replicates Solidity: keccak256(abi.encodePacked(s1, s2))
    Both strings are UTF-8 encoded and concatenated (no length prefix — packed encoding).
    """
    from Crypto.Hash import keccak
    k = keccak.new(digest_bits=256)
    k.update(s1.encode("utf-8") + s2.encode("utf-8"))
    return str(int(k.hexdigest(), 16))  # decimal string, matches uint256 tokenId


def generate_qr_image(token_id: str, serial: str, drug_name: str, batch_id: str) -> Image.Image:
    qr = qrcode.QRCode(
        version=None,
        error_correction=qrcode.constants.ERROR_CORRECT_H,
        box_size=8,
        border=2,
    )
    qr.add_data(token_id)
    qr.make(fit=True)

    img = qr.make_image(
        image_factory=StyledPilImage,
        module_drawer=RoundedModuleDrawer(),
    ).convert("RGB")

    # Add label below QR
    label_height = 60
    final = Image.new("RGB", (img.width, img.height + label_height), "white")
    final.paste(img, (0, 0))

    draw = ImageDraw.Draw(final)
    try:
        font_sm = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 11)
        font_xs = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 9)
    except OSError:
        font_sm = ImageFont.load_default()
        font_xs = font_sm

    draw.text((img.width // 2, img.height + 6),  drug_name[:30], fill="black", font=font_sm, anchor="mt")
    draw.text((img.width // 2, img.height + 22), f"Serial: {serial}",  fill="#555", font=font_xs, anchor="mt")
    draw.text((img.width // 2, img.height + 36), f"Batch: {batch_id}", fill="#555", font=font_xs, anchor="mt")
    draw.text((img.width // 2, img.height + 50), "nafchain.app",        fill="#008751", font=font_xs, anchor="mt")

    return final


def generate_pdf(images_with_labels: list, output_path: str, drug_name: str, batch_id: str):
    """Pack 20 QR codes per A4 page (4 columns × 5 rows)."""
    c = canvas.Canvas(output_path, pagesize=A4)
    page_w, page_h = A4
    cols, rows = 4, 5
    per_page = cols * rows
    cell_w = page_w / cols
    cell_h = (page_h - 30 * mm) / rows  # leave header space

    c.setFont("Helvetica-Bold", 14)
    c.drawCentredString(page_w / 2, page_h - 15 * mm, f"NafChain QR Codes — {drug_name} — {batch_id}")

    for idx, (img, label) in enumerate(images_with_labels):
        if idx > 0 and idx % per_page == 0:
            c.showPage()
            c.setFont("Helvetica-Bold", 14)
            c.drawCentredString(page_w / 2, page_h - 15 * mm, f"NafChain QR Codes — {drug_name} — {batch_id}")

        pos = idx % per_page
        col = pos % cols
        row = pos // cols

        x = col * cell_w + 5 * mm
        y = page_h - 30 * mm - (row + 1) * cell_h + 5 * mm

        # Save PIL image to temp file
        tmp = f"/tmp/qr_{idx}.png"
        img.save(tmp)
        c.drawImage(tmp, x, y, width=cell_w - 10 * mm, height=cell_h - 10 * mm, preserveAspectRatio=True)

    c.save()


def main():
    parser = argparse.ArgumentParser(description="NafChain QR Generator")
    parser.add_argument("--batch",  required=True, help="Batch ID, e.g. BATCH-2024-001")
    parser.add_argument("--drug",   required=True, help="Drug name")
    parser.add_argument("--count",  type=int, default=100, help="Number of packs")
    parser.add_argument("--out",    default="./qr_output", help="Output directory")
    parser.add_argument("--pdf",    action="store_true", help="Also generate PDF")
    args = parser.parse_args()

    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)

    print(f"Generating {args.count} QR codes for batch '{args.batch}'...")

    images = []
    token_ids = []

    for i in range(1, args.count + 1):
        serial   = f"{args.batch}-{str(i).zfill(7)}"
        token_id = keccak256_packed_strings(serial, args.batch)
        token_ids.append(token_id)

        img = generate_qr_image(token_id, serial, args.drug, args.batch)
        img_path = out_dir / f"{serial}.png"
        img.save(img_path)
        images.append((img, serial))

        if i % 100 == 0:
            print(f"  {i}/{args.count} done")

    # Save token ID list (for blockchain registration)
    ids_path = out_dir / "token_ids.txt"
    ids_path.write_text("\n".join(token_ids))
    print(f"Token IDs saved to {ids_path}")

    if args.pdf:
        pdf_path = str(out_dir / f"{args.batch}_qr_codes.pdf")
        generate_pdf(images, pdf_path, args.drug, args.batch)
        print(f"PDF saved to {pdf_path}")

    print(f"Done! {args.count} QR codes in {out_dir}")


if __name__ == "__main__":
    main()
