package com.tomadoi.app.sardry

import android.app.Application

class SardryApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        CrashLogHandler.install(this)
    }
}
