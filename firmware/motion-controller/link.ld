/* SPDX-FileCopyrightText: 2026 Elan8
 * SPDX-License-Identifier: MIT
 * A minimal image for LabWired: the vector table with the stack and reset entry, code and constants in flash, and
 * zero-initialised statics in RAM. LabWired starts RAM zeroed, so there is no startup code; every static of the
 * firmware starts at zero. */
INCLUDE memory.x
ENTRY(Reset)

SECTIONS
{
  .vector_table ORIGIN(FLASH) :
  {
    LONG(ORIGIN(RAM) + LENGTH(RAM));
    LONG(Reset + 1);
  } > FLASH

  .text : { *(.text*) *(.rodata*) } > FLASH

  .bss (NOLOAD) : { *(.bss*) *(COMMON) } > RAM

  /DISCARD/ : { *(.ARM.exidx*) *(.note.gnu.build-id*) }
}
