package com.kkllchkv.courier

import java.io.File
import java.io.FileOutputStream
import java.nio.file.Files
import java.nio.file.StandardCopyOption

/** Either the old content or the new one survives a crash, never a half of it. */
fun File.writeAtomically(bytes: ByteArray) {
    Files.createDirectories(parentFile!!.toPath())
    val temporary = File(parentFile, "$name.tmp")
    try {
        FileOutputStream(temporary).use {
            it.write(bytes)
            it.fd.sync()
        }
        Files.move(temporary.toPath(), toPath(), StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING)
    } finally {
        temporary.delete()
    }
}
